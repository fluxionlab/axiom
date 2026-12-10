///|
test "valid full schema covers all downstream concepts and isolates independent schemas" {
  let vector_type = @core.CustomPropertyTypeDesc::new(
    "embedding_vec",
    sqlite_type="BLOB",
    postgres_type="VECTOR(1536)",
    args=Some(Json::number(1536.0)),
  )

  let user_entity = @core.Entity::new(
    "User",
    properties=[
      @core.Property::string("email", nullable=false),
      @core.Property::string("name", nullable=false),
      @core.Property::string(
        "role",
        default_value=Some(
          @core.DefaultValueSpec::Literal(Json::string("member")),
        ),
      ),
      @core.Property::boolean(
        "active",
        default_value=Some(@core.DefaultValueSpec::Literal(Json::boolean(true))),
      ),
      @core.Property::json("profile"),
      @core.Property::custom("avatarVec", vector_type),
      @core.Property::int(
        "postCount",
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(
              record_name="Post",
              property_name=Some("posts"),
            ),
          ),
        ),
      ),
      @core.Property::float(
        "totalScore",
        computation=Some(
          @core.ComputationSpec::Summation({
            record_name: "Post",
            property_name: Some("posts"),
            value_field: "score",
            match_exp: None,
            attribute_query: ["score"],
            callback_name: None,
          }),
        ),
      ),
      @core.Property::float(
        "weightedScore",
        computation=Some(
          @core.ComputationSpec::WeightedSummation({
            record_name: "Post",
            property_name: Some("posts"),
            weight_field: "weight",
            value_field: "score",
            match_exp: None,
            attribute_query: ["score", "weight"],
            callback_name: None,
          }),
        ),
      ),
      @core.Property::float(
        "avgScore",
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "Post",
            property_name: Some("posts"),
            value_field: "score",
            match_exp: None,
            attribute_query: ["score"],
            callback_name: None,
          }),
        ),
      ),
      @core.Property::boolean(
        "allPublished",
        computation=Some(
          @core.ComputationSpec::Every({
            record_name: "Post",
            property_name: Some("posts"),
            match_exp: Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::Eq(Json::string("published")),
              ),
            ),
            attribute_query: ["status"],
            callback_name: None,
            not_empty: true,
          }),
        ),
      ),
      @core.Property::boolean(
        "hasPublished",
        computation=Some(
          @core.ComputationSpec::Any({
            record_name: "Post",
            property_name: Some("posts"),
            match_exp: Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::Eq(Json::string("published")),
              ),
            ),
            attribute_query: ["status"],
            callback_name: None,
          }),
        ),
      ),
    ],
    identity=Some(@core.EntityIdentity::new("user_email_identity", ["email"])),
    constraints=[
      @core.UniqueConstraint::new(
        "uniq_active_name",
        ["name"],
        where_clause=Some(
          @core.BoolExp::atom("active", @core.MatchOp::Eq(Json::boolean(true))),
        ),
        violation_code=Some("USER_NAME_TAKEN"),
      ),
    ],
    non_null_constraints=[@core.NonNullConstraint::new("nn_email", "email")],
  )

  let post_sm = @core.StateMachineSpec::new(
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("published"),
      @core.StateNodeSpec::new(
        "archived",
        compute_value_name=Some("archive_state_val"),
      ),
    ],
    initial_state="draft",
    transfers=[
      @core.StateTransferSpec::new(
        current="draft",
        next="published",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.postId",
        trigger_match=Some(
          @core.BoolExp::atom(
            "interactionName",
            @core.MatchOp::Eq(Json::string("publishPost")),
          ),
        ),
      ),
      @core.StateTransferSpec::new(
        current="published",
        next="archived",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.postId",
        compute_target_name=Some("resolve_archive_target"),
      ),
    ],
  )

  let post_seq = @core.ScopedSequenceSpec::new(
    name="post_seq_per_author",
    scope=[
      @core.ScopedSequenceScopeItem::RefScope(
        name="author",
        base_entity="User",
        path="author.id",
      ),
    ],
    initial_value=1L,
    step=1L,
  )

  let post_entity = @core.Entity::new(
    "Post",
    properties=[
      @core.Property::string("title", nullable=false),
      @core.Property::float(
        "score",
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
      ),
      @core.Property::float(
        "weight",
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(1.0))),
      ),
      @core.Property::timestamp(
        "createdAt",
        default_value=Some(@core.DefaultValueSpec::NowMs),
      ),
      @core.Property::string(
        "status",
        computation=Some(@core.ComputationSpec::StateMachine(post_sm)),
      ),
      @core.Property::int(
        "seqNo",
        computation=Some(@core.ComputationSpec::ScopedSequence(post_seq)),
      ),
      @core.Property::boolean(
        "isExpired",
        computation=Some(
          @core.ComputationSpec::RealTime({
            data_deps: [
              @core.DataDepSpec::new(
                "self_created",
                @core.DataDepKind::PropertyDep(property_path="createdAt"),
              ),
            ],
            attribute_query: ["createdAt"],
            callback_name: "check_post_expired",
            next_recompute_name: Some("next_expiry_ms"),
          }),
        ),
      ),
      @core.Property::string(
        "aiSummary",
        computation=Some(
          @core.ComputationSpec::Custom({
            name: "generate_ai_summary",
            data_deps: [
              @core.DataDepSpec::new(
                "title_dep",
                @core.DataDepKind::PropertyDep(property_path="title"),
              ),
            ],
            event_deps: [],
            attribute_query: ["title"],
            use_last_value: false,
            async_config: Some(
              @core.AsyncConfig::new(
                task_record_name="_AsyncSummaryTask_",
                max_retries=3,
                timeout_ms=Some(30000L),
                retention_ms=Some(86400000L),
              ),
            ),
            config: Some(Json::string("v1")),
          }),
        ),
      ),
    ],
    retention=Some(
      @core.EntityRetention::Cap(
        partition_by=["title"],
        retain_latest=100,
        order_by=["createdAt"],
        ttl=Some(
          @core.RetentionTtl::new(
            timestamp_property="createdAt",
            max_age_ms=86400000L,
          ),
        ),
      ),
    ),
  )

  let tag_entity = @core.Entity::new("Tag", properties=[
    @core.Property::string("label"),
  ])
  let audit_entity = @core.Entity::new(
    "AuditLog",
    properties=[
      @core.Property::string("summary"),
      @core.Property::timestamp("loggedAt"),
    ],
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "post_created",
            "Post",
            mutation_type=@core.MutationEventKind::Create,
          ),
        ]),
        callback_name: "build_audit_log",
        async_config: None,
      }),
    ),
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=[],
        ttl=@core.RetentionTtl::new(
          timestamp_property="loggedAt",
          max_age_ms=3600000L,
        ),
      ),
    ),
  )

  let published_posts = @core.Entity::filtered(
    "PublishedPost",
    base_entity="Post",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("published")),
    ),
  )

  let feed_item = @core.Entity::merged(
    "FeedItem",
    input_entities=["Post", "AuditLog"],
    common_properties=[@core.Property::string("kind")],
  )

  let user_posts_rel = @core.Relation::new(
    source="User",
    source_property="posts",
    target="Post",
    target_property="author",
    cardinality=@core.Cardinality::OneToMany,
    is_target_reliance=true,
  )

  let post_tags_rel = @core.Relation::new(
    source="Post",
    source_property="tags",
    target="Tag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("rank")],
  )

  let friends_rel = @core.Relation::new(
    name=Some("UserFriends"),
    source="User",
    source_property="friends",
    target="User",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )

  let featured_tags_rel = @core.Relation::filtered(
    name="FeaturedPostTags",
    base_relation=post_tags_rel.name,
    source="Post",
    source_property="featuredTags",
    target="Tag",
    target_property="featuredPosts",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::atom(
      "rank",
      @core.MatchOp::Gte(Json::number(10.0)),
    ),
  )

  let all_post_tags_rel = @core.Relation::merged(
    name="AllPostTags",
    input_relations=[post_tags_rel.name, featured_tags_rel.name],
    source="Post",
    source_property="allTags",
    target="Tag",
    target_property="allPosts",
    cardinality=@core.Cardinality::ManyToMany,
  )

  let total_posts_dict = @core.RealDictionary::new(
    "totalPosts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")),
    ),
  )

  let mirrored_dict = @core.RealDictionary::new(
    "mirroredTotalPosts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::RealDictionary({
        dictionary_name: "totalPosts",
        data_deps: [
          @core.DataDepSpec::new(
            "tp",
            @core.DataDepKind::DictionaryDep(dictionary_name="totalPosts"),
          ),
        ],
        callback_name: "mirror_dict",
      }),
    ),
  )

  let publish_interaction = @core.Interaction::new(
    name="publishPost",
    action=@core.Action::new("publish", kind=@core.ActionKind::Update),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "postId",
          @core.PayloadItemType::EntityRef("Post"),
          is_ref=true,
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::and_(
        @core.Conditions::single(
          @core.Condition::new(
            "is_author",
            handler_name=Some("check_post_author"),
          ),
        ),
        @core.Conditions::single(
          @core.Condition::new(
            "is_draft",
            predicate=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::Eq(Json::string("draft")),
              ),
            ),
          ),
        ),
      ),
    ),
    data=Some(
      @core.Data::new(
        "Post",
        policy=Some(@core.DataPolicy::new(attribute_query=["title", "status"])),
      ),
    ),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::RecordLock(
          record_name="Post",
          id_path="payload.postId",
          attribute_query=["status"],
        ),
      ]),
    ),
    idempotency=Some(
      @core.IdempotencySpec::new(
        "context.requestId",
        scope=@core.IdempotencyScope::InteractionScope,
      ),
    ),
  )

  let event_src = @core.EventSource::new(
    "postEvents",
    @core.interaction_event_entity_name,
    idempotency=Some(@core.IdempotencySpec::new("context.idempotencyKey")),
  )

  let side_effect = @core.RecordMutationSideEffect::new(
    name="notifyOnPublish",
    record_name="Post",
    handler_name="send_publish_webhook",
    mutation_types=[@core.MutationEventKind::Update],
  )

  let schema_a = @core.Schema::new(
    entities=[
      user_entity, post_entity, tag_entity, audit_entity, published_posts, feed_item,
    ],
    relations=[
      user_posts_rel, post_tags_rel, friends_rel, featured_tags_rel, all_post_tags_rel,
    ],
    dictionaries=[total_posts_dict, mirrored_dict],
    event_sources=[event_src],
    interactions=[publish_interaction],
    side_effects=[side_effect],
    custom_property_types=[vector_type],
  )

  // Verify isolation: constructing a second independent Schema with identical names must succeed
  let schema_b = @core.Schema::new(entities=[user_entity, post_entity], relations=[
    user_posts_rel,
  ])

  assert_eq(schema_a.entity_names().length(), 6)
  assert_eq(schema_a.relation_names().length(), 5)
  assert_true(schema_a.find_entity("User") is Some(_))
  assert_true(schema_a.find_relation("UserFriends") is Some(_))
  assert_true(schema_a.find_dictionary("totalPosts") is Some(_))
  assert_true(schema_a.find_event_source("postEvents") is Some(_))
  assert_true(schema_a.find_interaction("publishPost") is Some(_))
  assert_eq(schema_b.entity_names().length(), 2)

  // Derived fields & derived entities helpers
  let derived_fields = schema_a.derived_fields()
  assert_true(derived_fields.contains(("User", "postCount")))
  assert_true(derived_fields.contains(("Post", "status")))
  assert_false(derived_fields.contains(("Post", "title")))

  let derived_entities = schema_a.derived_entities()
  assert_true(derived_entities.contains("AuditLog"))
  assert_true(derived_entities.contains("PublishedPost"))
  assert_true(derived_entities.contains("FeedItem"))
  assert_false(derived_entities.contains("User"))

  // ComputationSpec helpers
  assert_true(@core.ComputationSpec::StateMachine(post_sm).is_event_based())
  assert_true(@core.ComputationSpec::ScopedSequence(post_seq).is_event_based())
  assert_false(
    @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")).is_event_based(),
  )
}

///|
test "bool_exp combinators and referenced_keys" {
  let e1 = @core.BoolExp::atom(
    "status",
    @core.MatchOp::Eq(Json::string("open")),
  )
  let e2 = @core.BoolExp::atom(
    "priority",
    @core.MatchOp::Gte(Json::number(2.0)),
  )
  let e3 = @core.BoolExp::atom(
    "status",
    @core.MatchOp::Ne(Json::string("closed")),
  )
  let combined = @core.BoolExp::all([
    e1,
    @core.BoolExp::or_(e2, @core.BoolExp::not_(e3)),
  ])
  assert_eq(combined.referenced_keys(), ["status", "priority"])
  assert_eq(@core.BoolExp::all([]), @core.BoolExp::True)
  assert_eq(@core.BoolExp::any([]), @core.BoolExp::False)
}

///|
fn capture_schema_error(
  build : () -> @core.Schema raise @core.SchemaError,
) -> @core.SchemaError? {
  try {
    let _ = build()
    None
  } catch {
    e => Some(e)
  }
}

///|
test "rejects duplicate entity and property names and reserved property names" {
  let u1 = @core.Entity::new("User", properties=[@core.Property::string("name")])
  let dup_entity_err = capture_schema_error(() => {
    @core.Schema::new(entities=[u1, u1])
  })
  assert_true(
    dup_entity_err
    is Some(@core.SchemaError::DuplicateName(kind="Entity", name="User")),
  )

  let dup_prop = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::string("name"),
  ])
  let dup_prop_err = capture_schema_error(() => {
    @core.Schema::new(entities=[dup_prop])
  })
  assert_true(
    dup_prop_err is Some(@core.SchemaError::DuplicateName(kind="Property", ..)),
  )

  let reserved_id = @core.Entity::new("User", properties=[
    @core.Property::string("id"),
  ])
  let reserved_err = capture_schema_error(() => {
    @core.Schema::new(entities=[reserved_id])
  })
  assert_true(
    reserved_err
    is Some(
      @core.SchemaError::InvalidIdentifier(kind="Property", name="id", ..),
    ),
  )

  let bad_name = @core.Entity::new("123BadName")
  let bad_name_err = capture_schema_error(() => {
    @core.Schema::new(entities=[bad_name])
  })
  assert_true(
    bad_name_err
    is Some(@core.SchemaError::InvalidIdentifier(kind="Entity", ..)),
  )

  // Relation reserved property name 'source' rejected
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let bad_rel_prop = @core.Relation::new(
    source="User",
    source_property="posts",
    target="Post",
    target_property="author",
    cardinality=@core.Cardinality::OneToMany,
    properties=[@core.Property::string("source")],
  )
  let rel_reserved_err = capture_schema_error(() => {
    @core.Schema::new(entities=[u1, post], relations=[bad_rel_prop])
  })
  assert_true(
    rel_reserved_err
    is Some(
      @core.SchemaError::InvalidIdentifier(kind="Property", name="source", ..),
    ),
  )
}

///|
test "rejects unknown references across relations, views, constraints, computations, and interactions" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])

  // Relation with unknown target
  let bad_rel = @core.Relation::new(
    source="User",
    source_property="posts",
    target="MissingPost",
    target_property="author",
    cardinality=@core.Cardinality::OneToMany,
  )
  let r1 = capture_schema_error(() => {
    @core.Schema::new(entities=[user], relations=[bad_rel])
  })
  assert_true(
    r1 is Some(@core.SchemaError::UnknownReference(ref_name="MissingPost", ..)),
  )

  // FilteredEntity referencing missing base
  let bad_filtered = @core.Entity::filtered(
    "ActiveUser",
    base_entity="Ghost",
    match_exp=@core.BoolExp::True,
  )
  let r2 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, bad_filtered])
  })
  assert_true(
    r2 is Some(@core.SchemaError::UnknownReference(ref_name="Ghost", ..)),
  )

  // UniqueConstraint referencing unknown property in properties and where_clause
  let bad_uc = @core.Entity::new(
    "User",
    properties=[@core.Property::string("name")],
    constraints=[@core.UniqueConstraint::new("u_missing", ["email"])],
  )
  let r3 = capture_schema_error(() => @core.Schema::new(entities=[bad_uc]))
  assert_true(
    r3 is Some(@core.SchemaError::UnknownReference(ref_name="email", ..)),
  )

  let bad_uc_where = @core.Entity::new(
    "User",
    properties=[@core.Property::string("name")],
    constraints=[
      @core.UniqueConstraint::new(
        "u_where",
        ["name"],
        where_clause=Some(
          @core.BoolExp::atom("deletedAt", @core.MatchOp::IsNull),
        ),
      ),
    ],
  )
  let r3b = capture_schema_error(() => {
    @core.Schema::new(entities=[bad_uc_where])
  })
  assert_true(
    r3b is Some(@core.SchemaError::UnknownReference(ref_name="deletedAt", ..)),
  )

  // Count referencing unknown relation property
  let bad_count_prop = @core.Entity::new("User", properties=[
    @core.Property::int(
      "postCount",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="User",
            property_name=Some("nonExistentRel"),
          ),
        ),
      ),
    ),
  ])
  let r4 = capture_schema_error(() => {
    @core.Schema::new(entities=[bad_count_prop])
  })
  assert_true(
    r4
    is Some(
      @core.SchemaError::UnknownReference(ref_kind="RelationProperty", ..),
    ),
  )

  // Interaction payload referencing unknown entity
  let bad_inter = @core.Interaction::new(
    name="createOrder",
    action=@core.Action::new("create", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new("item", @core.PayloadItemType::EntityRef("Item")),
      ]),
    ),
  )
  let r5 = capture_schema_error(() => {
    @core.Schema::new(entities=[user], interactions=[bad_inter])
  })
  assert_true(
    r5 is Some(@core.SchemaError::UnknownReference(ref_name="Item", ..)),
  )
}

///|
test "rejects invalid cardinalities, conflicting declarations, and invalid identity or retention" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])

  // Symmetric relation must be ManyToMany
  let bad_sym = @core.Relation::new(
    source="User",
    source_property="spouse",
    target="User",
    target_property="spouse",
    cardinality=@core.Cardinality::OneToOne,
    is_symmetric=true,
  )
  let c1 = capture_schema_error(() => {
    @core.Schema::new(entities=[user], relations=[bad_sym])
  })
  assert_true(c1 is Some(@core.SchemaError::InvalidCardinality(..)))

  // Target reliance requires 1:1 or 1:n (not n:1 or n:n)
  let bad_rel = @core.Relation::new(
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
    is_target_reliance=true,
  )
  let c2 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, post], relations=[bad_rel])
  })
  assert_true(c2 is Some(@core.SchemaError::InvalidCardinality(..)))

  // Entity declaring both filtered and merged
  let dual_mode = @core.Entity::new(
    "Dual",
    filtered=Some(
      @core.FilteredEntitySpec::new(
        base_entity="User",
        match_exp=@core.BoolExp::True,
      ),
    ),
    merged=Some(@core.MergedEntitySpec::new(input_entities=["User"])),
  )
  let c3 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, dual_mode])
  })
  assert_true(
    c3 is Some(@core.SchemaError::ConflictingDeclaration(kind="Entity", ..)),
  )

  // Property declaring both default_value and computation
  let conflict_prop = @core.Entity::new("Counter", properties=[
    @core.Property::int(
      "n",
      default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="User")),
      ),
    ),
  ])
  let c4 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, conflict_prop])
  })
  assert_true(
    c4 is Some(@core.SchemaError::ConflictingDeclaration(kind="Property", ..)),
  )

  // Identity on JSON property rejected
  let bad_id_entity = @core.Entity::new(
    "Doc",
    properties=[@core.Property::json("meta")],
    identity=Some(@core.EntityIdentity::new("doc_id", ["meta"])),
  )
  let c5 = capture_schema_error(() => {
    @core.Schema::new(entities=[bad_id_entity])
  })
  assert_true(c5 is Some(@core.SchemaError::InvalidIdentity(..)))

  // Retention combined with _isDeleted_ rejected
  let bad_ret = @core.Entity::new(
    "Log",
    properties=[
      @core.Property::boolean(@core.hard_deletion_property_name),
      @core.Property::timestamp("ts"),
    ],
    retention=Some(
      @core.EntityRetention::Ttl(
        partition_by=[],
        ttl=@core.RetentionTtl::new(timestamp_property="ts", max_age_ms=1000L),
      ),
    ),
  )
  let c6 = capture_schema_error(() => @core.Schema::new(entities=[bad_ret]))
  assert_true(c6 is Some(@core.SchemaError::InvalidRetention(..)))

  // Custom property type colliding with builtin name rejected
  let bad_custom = @core.CustomPropertyTypeDesc::new(
    "string",
    sqlite_type="TEXT",
    postgres_type="TEXT",
  )
  let c7 = capture_schema_error(() => {
    @core.Schema::new(custom_property_types=[bad_custom])
  })
  assert_true(c7 is Some(@core.SchemaError::InvalidPropertyType(..)))

  // FilteredRelation with mismatched cardinality rejected
  let base_rel = @core.Relation::new(
    name=Some("UserPosts"),
    source="User",
    source_property="posts",
    target="Post",
    target_property="author",
    cardinality=@core.Cardinality::OneToMany,
  )
  let bad_frel = @core.Relation::filtered(
    name="PinnedUserPosts",
    base_relation="UserPosts",
    source="User",
    source_property="pinnedPosts",
    target="Post",
    target_property="pinnedAuthor",
    cardinality=@core.Cardinality::ManyToMany,
    match_exp=@core.BoolExp::True,
  )
  let c8 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, post], relations=[base_rel, bad_frel])
  })
  assert_true(
    c8
    is Some(
      @core.SchemaError::ConflictingDeclaration(kind="FilteredRelation", ..),
    ),
  )
}

///|
test "rejects malformed StateMachine, ScopedSequence, AsyncConfig, and unsafe BoolExp keys" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])

  // StateMachine with unknown initial_state
  let bad_sm = @core.Entity::new("Order", properties=[
    @core.Property::string(
      "state",
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[@core.StateNodeSpec::new("pending")],
            initial_state="unknown_state",
            transfers=[],
          ),
        ),
      ),
    ),
  ])
  let e1 = capture_schema_error(() => @core.Schema::new(entities=[bad_sm]))
  assert_true(
    e1 is Some(@core.SchemaError::UnknownReference(ref_kind="StateNode", ..)),
  )

  // ScopedSequence with non-positive step
  let bad_seq = @core.Entity::new("Invoice", properties=[
    @core.Property::int(
      "num",
      computation=Some(
        @core.ComputationSpec::ScopedSequence(
          @core.ScopedSequenceSpec::new(
            name="inv_seq",
            scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="year",
                scalar_type=@core.ScalarType::Int,
                path="year",
              ),
            ],
            step=0L,
          ),
        ),
      ),
    ),
  ])
  let e2 = capture_schema_error(() => @core.Schema::new(entities=[bad_seq]))
  assert_true(e2 is Some(@core.SchemaError::InvalidComputation(..)))

  // AsyncConfig with negative max_retries
  let bad_async = @core.Entity::new("Job", properties=[
    @core.Property::string(
      "out",
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "async_job",
          data_deps: [],
          event_deps: [],
          attribute_query: [],
          use_last_value: false,
          async_config: Some(@core.AsyncConfig::new(max_retries=-1)),
          config: None,
        }),
      ),
    ),
  ])
  let e3 = capture_schema_error(() => @core.Schema::new(entities=[bad_async]))
  assert_true(e3 is Some(@core.SchemaError::InvalidComputation(..)))

  // Global dictionary Count with property_name rejected
  let bad_global_count = @core.RealDictionary::new(
    "globalCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="User", property_name=Some("posts")),
      ),
    ),
  )
  let e4 = capture_schema_error(() => {
    @core.Schema::new(entities=[user], dictionaries=[bad_global_count])
  })
  assert_true(e4 is Some(@core.SchemaError::InvalidComputation(..)))

  // Unsafe BoolExp key rejected on FilteredEntity
  let bad_boolexp = @core.Entity::filtered(
    "InjectedView",
    base_entity="User",
    match_exp=@core.BoolExp::atom(
      "name; DROP TABLE User",
      @core.MatchOp::IsNotNull,
    ),
  )
  let e5 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, bad_boolexp])
  })
  assert_true(e5 is Some(@core.SchemaError::InvalidIdentifier(..)))
}

///|
test "rejects computation combined with filtered/merged and unknown nested match_exp fields" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status"),
  ])
  let rel = @core.Relation::new(
    name=Some("UserPosts"),
    source="User",
    source_property="posts",
    target="Post",
    target_property="author",
    cardinality=@core.Cardinality::OneToMany,
  )

  // 1. Entity cannot declare both computation and filtered
  let comp_and_filtered = @core.Entity::new(
    "BadEntity",
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "title",
        ]),
        callback_name: "project",
        async_config: None,
      }),
    ),
    filtered=Some(
      @core.FilteredEntitySpec::new(
        base_entity="Post",
        match_exp=@core.BoolExp::atom("status", @core.MatchOp::IsNotNull),
      ),
    ),
  )
  let err1 = capture_schema_error(() => {
    @core.Schema::new(entities=[post, comp_and_filtered])
  })
  assert_true(
    err1 is Some(@core.SchemaError::ConflictingDeclaration(kind="Entity", ..)),
  )

  // 2. Relation cannot declare both computation and merged
  let comp_and_merged_rel = @core.Relation::new(
    name=Some("BadRel"),
    source="User",
    source_property="badPosts",
    target="Post",
    target_property="badAuthor",
    cardinality=@core.Cardinality::OneToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::DataTrack(record_name="Post", attribute_query=[
          "title",
        ]),
        callback_name: "derive_rel",
        async_config: None,
      }),
    ),
    merged=Some(@core.MergedRelationSpec::new(input_relations=["UserPosts"])),
  )
  let err2 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, post], relations=[
      rel, comp_and_merged_rel,
    ])
  })
  assert_true(
    err2 is Some(@core.SchemaError::ConflictingDeclaration(kind="Relation", ..)),
  )

  // 3. FilteredEntity match_exp referencing unknown property rejected
  let bad_filtered_field = @core.Entity::filtered(
    "GhostFieldView",
    base_entity="Post",
    match_exp=@core.BoolExp::atom("nonexistent", @core.MatchOp::IsNotNull),
  )
  let err3 = capture_schema_error(() => {
    @core.Schema::new(entities=[user, post, bad_filtered_field], relations=[rel])
  })
  assert_true(
    err3
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="FilteredEntity",
        ref_name="Post.nonexistent",
        ..
      ),
    ),
  )

  // 4. Nested match_exp in CountSpec / DataDepKind::RecordDep / Interaction.data.policy / MatchLock rejected
  let bad_count_match = @core.RealDictionary::new(
    "badCount",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Post",
          match_exp=Some(
            @core.BoolExp::atom(
              "ghost_col",
              @core.MatchOp::Eq(Json::string("x")),
            ),
          ),
        ),
      ),
    ),
  )
  let err4 = capture_schema_error(() => {
    @core.Schema::new(entities=[post], dictionaries=[bad_count_match])
  })
  assert_true(
    err4
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="Count",
        ref_name="Post.ghost_col",
        ..
      ),
    ),
  )

  let bad_dep_match = @core.RealDictionary::new(
    "badDep",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Custom({
        name: "c_dep",
        data_deps: [
          @core.DataDepSpec::new(
            "posts",
            @core.DataDepKind::RecordDep(
              record_name="Post",
              attribute_query=["title"],
              match_exp=Some(
                @core.BoolExp::atom("no_such_field", @core.MatchOp::IsNull),
              ),
            ),
          ),
        ],
        event_deps: [],
        attribute_query: [],
        use_last_value: false,
        async_config: None,
        config: None,
      }),
    ),
  )
  let err5 = capture_schema_error(() => {
    @core.Schema::new(entities=[post], dictionaries=[bad_dep_match])
  })
  assert_true(
    err5
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="DataDepSpec",
        ref_name="Post.no_such_field",
        ..
      ),
    ),
  )

  let bad_lock_interaction = @core.Interaction::new(
    name="LockPost",
    action=@core.Action::new("lock", kind=@core.ActionKind::Update),
    admission_snapshot=Some(
      @core.AdmissionSnapshot::new([
        @core.AdmissionLockMode::MatchLock(
          record_name="Post",
          match_exp=@core.BoolExp::atom(
            "missing_lock_col",
            @core.MatchOp::IsNotNull,
          ),
          attribute_query=["status"],
        ),
      ]),
    ),
  )
  let err6 = capture_schema_error(() => {
    @core.Schema::new(entities=[post], interactions=[bad_lock_interaction])
  })
  assert_true(
    err6
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="Interaction",
        ref_name="Post.missing_lock_col",
        ..
      ),
    ),
  )

  // 5. Valid dotted relation path in match_exp & derived_relations helper
  let valid_filtered = @core.Entity::filtered(
    "AuthoredPosts",
    base_entity="Post",
    match_exp=@core.BoolExp::atom("author.name", @core.MatchOp::IsNotNull),
  )
  let filtered_rel = @core.Relation::filtered(
    name="FeaturedUserPosts",
    base_relation="UserPosts",
    source="User",
    source_property="featuredPosts",
    target="Post",
    target_property="featuredAuthor",
    cardinality=@core.Cardinality::OneToMany,
    match_exp=@core.BoolExp::atom("id", @core.MatchOp::IsNotNull),
  )
  let ok_schema = @core.Schema::new(entities=[user, post, valid_filtered], relations=[
    rel, filtered_rel,
  ])
  assert_eq(ok_schema.derived_relations(), ["FeaturedUserPosts"])
}

///|
test "Schema rejects multi-hop FilteredEntity and FilteredRelation base cycles" {
  let base_user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let base_post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let cyc_a = @core.Entity::filtered(
    "ViewA",
    base_entity="ViewB",
    match_exp=@core.BoolExp::True,
  )
  let cyc_b = @core.Entity::filtered(
    "ViewB",
    base_entity="ViewA",
    match_exp=@core.BoolExp::True,
  )
  let err_ent_2hop = capture_schema_error(() => {
    @core.Schema::new(entities=[base_user, cyc_a, cyc_b])
  })
  assert_true(
    err_ent_2hop
    is Some(
      @core.SchemaError::ConflictingDeclaration(kind="FilteredEntity", ..),
    ),
  )

  let cyc_1 = @core.Entity::filtered(
    "C1",
    base_entity="C2",
    match_exp=@core.BoolExp::True,
  )
  let cyc_2 = @core.Entity::filtered(
    "C2",
    base_entity="C3",
    match_exp=@core.BoolExp::True,
  )
  let cyc_3 = @core.Entity::filtered(
    "C3",
    base_entity="C1",
    match_exp=@core.BoolExp::True,
  )
  let err_ent_3hop = capture_schema_error(() => {
    @core.Schema::new(entities=[base_user, cyc_1, cyc_2, cyc_3])
  })
  assert_true(
    err_ent_3hop
    is Some(
      @core.SchemaError::ConflictingDeclaration(kind="FilteredEntity", ..),
    ),
  )

  let rel_a = @core.Relation::filtered(
    name="RelA",
    base_relation="RelB",
    source="User",
    source_property="postsA",
    target="Post",
    target_property="authorA",
    cardinality=@core.Cardinality::OneToMany,
    match_exp=@core.BoolExp::True,
  )
  let rel_b = @core.Relation::filtered(
    name="RelB",
    base_relation="RelA",
    source="User",
    source_property="postsB",
    target="Post",
    target_property="authorB",
    cardinality=@core.Cardinality::OneToMany,
    match_exp=@core.BoolExp::True,
  )
  let err_rel_2hop = capture_schema_error(() => {
    @core.Schema::new(entities=[base_user, base_post], relations=[rel_a, rel_b])
  })
  assert_true(
    err_rel_2hop
    is Some(
      @core.SchemaError::ConflictingDeclaration(kind="FilteredRelation", ..),
    ),
  )
}

///|
test "namespaced identifiers accepted on EventSource/Interaction and rejected on SQL schema concepts" {
  assert_true(@core.is_valid_namespaced_identifier("approveOrder"))
  assert_true(@core.is_valid_namespaced_identifier("OrderFlow:approve"))
  assert_true(@core.is_valid_namespaced_identifier("_Flow1:_Step2"))
  assert_true(!@core.is_valid_namespaced_identifier(""))
  assert_true(!@core.is_valid_namespaced_identifier(":approve"))
  assert_true(!@core.is_valid_namespaced_identifier("OrderFlow:"))
  assert_true(!@core.is_valid_namespaced_identifier("A:B:C"))
  assert_true(!@core.is_valid_namespaced_identifier("1Flow:approve"))
  assert_true(!@core.is_valid_namespaced_identifier("Flow:1approve"))

  let doc = @core.Entity::new("Doc", properties=[
    @core.Property::string("title"),
  ])
  let schema = @core.Schema::new(
    entities=[doc],
    event_sources=[
      @core.EventSource::new(
        "ApprovalFlow:submitEvent", @core.interaction_event_entity_name,
      ),
    ],
    interactions=[
      @core.Interaction::new(
        name="ApprovalFlow:submit",
        action=@core.Action::new("submit"),
      ),
    ],
  )
  assert_true(schema.find_event_source("ApprovalFlow:submitEvent") is Some(_))
  assert_true(schema.find_interaction("ApprovalFlow:submit") is Some(_))

  // SQL-backed concepts MUST continue rejecting colon ':'
  let bad_ent = capture_schema_error(() => {
    @core.Schema::new(entities=[@core.Entity::new("Flow:Doc")])
  })
  assert_true(
    bad_ent is Some(@core.SchemaError::InvalidIdentifier(kind="Entity", ..)),
  )

  let bad_prop = capture_schema_error(() => {
    @core.Schema::new(entities=[
      @core.Entity::new("Doc", properties=[@core.Property::string("ns:title")]),
    ])
  })
  assert_true(
    bad_prop is Some(@core.SchemaError::InvalidIdentifier(kind="Property", ..)),
  )

  let bad_rel = capture_schema_error(() => {
    @core.Schema::new(entities=[doc], relations=[
      @core.Relation::new(
        name=Some("Flow:Links"),
        source="Doc",
        source_property="links",
        target="Doc",
        target_property="linkedBy",
        cardinality=@core.Cardinality::ManyToMany,
      ),
    ])
  })
  assert_true(
    bad_rel is Some(@core.SchemaError::InvalidIdentifier(kind="Relation", ..)),
  )

  let bad_dict = capture_schema_error(() => {
    @core.Schema::new(dictionaries=[
      @core.RealDictionary::new("Flow:total", @core.ScalarType::Int),
    ])
  })
  assert_true(
    bad_dict
    is Some(@core.SchemaError::InvalidIdentifier(kind="RealDictionary", ..)),
  )

  let bad_it = capture_schema_error(() => {
    @core.Schema::new(interactions=[
      @core.Interaction::new(name="A:B:C", action=@core.Action::new("act")),
    ])
  })
  assert_true(
    bad_it is Some(@core.SchemaError::InvalidIdentifier(kind="Interaction", ..)),
  )
}

///|
test "MergedEntity and MergedRelation schema conflict and cycle validation" {
  // 1. Cross-input property type conflict fails fast
  let a = @core.Entity::new("A", properties=[@core.Property::string("score")])
  let b = @core.Entity::new("B", properties=[@core.Property::int("score")])
  let m_conflict = @core.Entity::merged("M", input_entities=["A", "B"])
  let err_type = capture_schema_error(() => {
    @core.Schema::new(entities=[a, b, m_conflict])
  })
  assert_true(
    err_type
    is Some(@core.SchemaError::ConflictingDeclaration(kind="MergedEntity", ..)),
  )

  // 2. common_properties type conflict fails fast
  let a_ok = @core.Entity::new("A", properties=[@core.Property::string("code")])
  let b_ok = @core.Entity::new("B", properties=[@core.Property::string("code")])
  let m_cp_conflict = @core.Entity::merged("M", input_entities=["A", "B"], common_properties=[
    @core.Property::int("code"),
  ])
  let err_cp = capture_schema_error(() => {
    @core.Schema::new(entities=[a_ok, b_ok, m_cp_conflict])
  })
  assert_true(
    err_cp
    is Some(@core.SchemaError::ConflictingDeclaration(kind="MergedEntity", ..)),
  )

  // 3. User property named "__type" on merged input fails fast
  let bad_disc = @core.Entity::new("BadDisc", properties=[
    @core.Property::string("__type"),
  ])
  let m_disc = @core.Entity::merged("MDisc", input_entities=["BadDisc", "B"])
  let err_disc = capture_schema_error(() => {
    @core.Schema::new(entities=[bad_disc, b_ok, m_disc])
  })
  assert_true(
    err_disc
    is Some(@core.SchemaError::ConflictingDeclaration(kind="MergedEntity", ..)),
  )

  // 4. Cyclic MergedEntity <-> FilteredEntity fails fast
  let m_cyc = @core.Entity::merged("MCyc", input_entities=["FCyc"])
  let f_cyc = @core.Entity::filtered(
    "FCyc",
    base_entity="MCyc",
    match_exp=@core.BoolExp::True,
  )
  let err_cyc = capture_schema_error(() => {
    @core.Schema::new(entities=[m_cyc, f_cyc])
  })
  assert_true(err_cyc is Some(@core.SchemaError::ConflictingDeclaration(..)))

  // 5. Same concrete entity in two unrelated top-level MergedEntities fails fast
  let c_ent = @core.Entity::new("C", properties=[
    @core.Property::string("label"),
  ])
  let m1 = @core.Entity::merged("M1", input_entities=["A", "B"])
  let m2 = @core.Entity::merged("M2", input_entities=["A", "C"])
  let err_multi = capture_schema_error(() => {
    @core.Schema::new(entities=[a_ok, b_ok, c_ent, m1, m2])
  })
  assert_true(
    err_multi
    is Some(@core.SchemaError::ConflictingDeclaration(kind="MergedEntity", ..)),
  )

  // 6. MergedRelation property type conflict fails fast
  let u = @core.Entity::new("U", properties=[@core.Property::string("name")])
  let p = @core.Entity::new("P", properties=[@core.Property::string("title")])
  let r1 = @core.Relation::new(
    name=Some("R1"),
    source="U",
    source_property="p1",
    target="P",
    target_property="u1",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::int("weight")],
  )
  let r2 = @core.Relation::new(
    name=Some("R2"),
    source="U",
    source_property="p2",
    target="P",
    target_property="u2",
    cardinality=@core.Cardinality::ManyToMany,
    properties=[@core.Property::string("weight")],
  )
  let mr = @core.Relation::merged(
    name="MR",
    input_relations=["R1", "R2"],
    source="U",
    source_property="allP",
    target="P",
    target_property="allU",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let err_mr = capture_schema_error(() => {
    @core.Schema::new(entities=[u, p], relations=[r1, r2, mr])
  })
  assert_true(
    err_mr
    is Some(
      @core.SchemaError::ConflictingDeclaration(kind="MergedRelation", ..),
    ),
  )
}

///|
test "[Q08-C2-T1] Entity.identity guards: default_value, computation, unconditional same-set UniqueConstraint, and MergedEntity sharing" {
  // 1a. Entity.identity property with Literal default_value rejected
  let id_lit_default = @core.Entity::new(
    "TokenLit",
    properties=[
      @core.Property::string(
        "code",
        default_value=Some(@core.DefaultValueSpec::Literal(Json::string("x"))),
      ),
    ],
    identity=Some(@core.EntityIdentity::new("by_code", ["code"])),
  )
  let e_lit = capture_schema_error(() => {
    @core.Schema::new(entities=[id_lit_default])
  })
  assert_true(
    e_lit is Some(@core.SchemaError::InvalidIdentity(entity="TokenLit", ..)),
  )

  // 1b. Entity.identity property with NowMs default_value rejected
  let id_now_default = @core.Entity::new(
    "TokenNow",
    properties=[
      @core.Property::timestamp(
        "ts",
        default_value=Some(@core.DefaultValueSpec::NowMs),
      ),
    ],
    identity=Some(@core.EntityIdentity::new("by_ts", ["ts"])),
  )
  let e_now = capture_schema_error(() => {
    @core.Schema::new(entities=[id_now_default])
  })
  assert_true(
    e_now is Some(@core.SchemaError::InvalidIdentity(entity="TokenNow", ..)),
  )

  // 1c. Composite Entity.identity where second property has NamedGenerator default_value rejected
  let id_gen_default = @core.Entity::new(
    "TokenGen",
    properties=[
      @core.Property::string("tenant"),
      @core.Property::string(
        "ext_id",
        default_value=Some(@core.DefaultValueSpec::NamedGenerator("uuid_v4")),
      ),
    ],
    identity=Some(
      @core.EntityIdentity::new("by_tenant_ext", ["tenant", "ext_id"]),
    ),
  )
  let e_gen = capture_schema_error(() => {
    @core.Schema::new(entities=[id_gen_default])
  })
  assert_true(
    e_gen is Some(@core.SchemaError::InvalidIdentity(entity="TokenGen", ..)),
  )

  // 1d. Entity.identity property with inline computation rejected
  let id_computed_prop = @core.Entity::new(
    "TokenExpr",
    properties=[
      @core.Property::int(
        "code",
        computation=Some(
          @core.ComputationSpec::Count(
            @core.CountSpec::new(record_name="TokenSource"),
          ),
        ),
      ),
    ],
    identity=Some(@core.EntityIdentity::new("by_code", ["code"])),
  )
  let id_source = @core.Entity::new("TokenSource", properties=[
    @core.Property::string("label"),
  ])
  let e_ccomp = capture_schema_error(() => {
    @core.Schema::new(entities=[id_source, id_computed_prop])
  })
  assert_true(
    e_ccomp is Some(@core.SchemaError::InvalidIdentity(entity="TokenExpr", ..)),
  )

  // 1e. Legal twin: non-identity property on the same entity MAY declare default_value
  let id_legal_default = @core.Entity::new(
    "TokenOk",
    properties=[
      @core.Property::string("tenant", nullable=false),
      @core.Property::string("ext_id", nullable=false),
      @core.Property::string(
        "status",
        default_value=Some(
          @core.DefaultValueSpec::Literal(Json::string("active")),
        ),
      ),
    ],
    identity=Some(
      @core.EntityIdentity::new("by_tenant_ext", ["tenant", "ext_id"]),
    ),
  )
  let ok_default_schema = @core.Schema::new(entities=[id_legal_default])
  assert_true(ok_default_schema.find_entity("TokenOk") is Some(_))

  // 2a. Entity.identity + unconditional UniqueConstraint on identical single-column set rejected
  let id_uc_single = @core.Entity::new(
    "UserSingle",
    properties=[@core.Property::string("email", nullable=false)],
    identity=Some(@core.EntityIdentity::new("id_email", ["email"])),
    constraints=[@core.UniqueConstraint::new("uc_email", ["email"])],
  )
  let e_uc1 = capture_schema_error(() => {
    @core.Schema::new(entities=[id_uc_single])
  })
  assert_true(
    e_uc1 is Some(@core.SchemaError::InvalidIdentity(entity="UserSingle", ..)),
  )

  // 2b. Composite Entity.identity + unconditional UniqueConstraint on REORDERED same property set rejected
  let id_uc_reordered = @core.Entity::new(
    "Receipt",
    properties=[
      @core.Property::string("merchant", nullable=false),
      @core.Property::string("tx_id", nullable=false),
      @core.Property::string("ref_no"),
    ],
    identity=Some(@core.EntityIdentity::new("id_m_tx", ["merchant", "tx_id"])),
    constraints=[
      @core.UniqueConstraint::new("uc_ref_no", ["ref_no"]),
      @core.UniqueConstraint::new("uc_tx_m_rev", ["tx_id", "merchant"]),
    ],
  )
  let e_uc2 = capture_schema_error(() => {
    @core.Schema::new(entities=[id_uc_reordered])
  })
  assert_true(
    e_uc2 is Some(@core.SchemaError::InvalidIdentity(entity="Receipt", ..)),
  )

  // 2c. Legal twins: partial UniqueConstraint (with where_clause) on SAME property set,
  // and unconditional UniqueConstraints on subset / superset / disjoint property sets are ALLOWED
  let id_uc_legal = @core.Entity::new(
    "ReceiptLegal",
    properties=[
      @core.Property::string("merchant", nullable=false),
      @core.Property::string("tx_id", nullable=false),
      @core.Property::string("region"),
      @core.Property::string("email"),
      @core.Property::boolean("active"),
    ],
    identity=Some(@core.EntityIdentity::new("id_m_tx", ["merchant", "tx_id"])),
    constraints=[
      // Same property set (reordered) WITH where_clause -> allowed
      @core.UniqueConstraint::new(
        "uc_partial_same",
        ["tx_id", "merchant"],
        where_clause=Some(
          @core.BoolExp::atom("active", @core.MatchOp::Eq(Json::boolean(true))),
        ),
      ),
      // Proper subset -> allowed
      @core.UniqueConstraint::new("uc_subset", ["merchant"]),
      // Proper superset -> allowed
      @core.UniqueConstraint::new("uc_superset", ["merchant", "tx_id", "region"]),
      // Disjoint -> allowed
      @core.UniqueConstraint::new("uc_disjoint", ["email"]),
    ],
  )
  let ok_uc_schema = @core.Schema::new(entities=[id_uc_legal])
  assert_true(ok_uc_schema.find_entity("ReceiptLegal") is Some(_))

  // 3a. Entity.identity directly included in MergedEntity rejected
  let plain_a = @core.Entity::new("PlainA", properties=[
    @core.Property::string("code"),
  ])
  let plain_b = @core.Entity::new("PlainB", properties=[
    @core.Property::string("code"),
  ])
  let id_ent = @core.Entity::new(
    "IdEnt",
    properties=[
      @core.Property::string("code", nullable=false),
      @core.Property::string("tier"),
    ],
    identity=Some(@core.EntityIdentity::new("id_code", ["code"])),
  )
  let merged_direct = @core.Entity::merged("MergedDirect", input_entities=[
    "IdEnt", "PlainA",
  ])
  let e_m1 = capture_schema_error(() => {
    @core.Schema::new(entities=[id_ent, plain_a, merged_direct])
  })
  assert_true(
    e_m1 is Some(@core.SchemaError::InvalidIdentity(entity="IdEnt", ..)),
  )

  // 3b. Entity.identity included in MergedEntity via single-hop and multi-hop FilteredEntity chain rejected
  let filt_1 = @core.Entity::filtered(
    "Filt1",
    base_entity="IdEnt",
    match_exp=@core.BoolExp::atom(
      "tier",
      @core.MatchOp::Eq(Json::string("vip")),
    ),
  )
  let filt_2 = @core.Entity::filtered(
    "Filt2",
    base_entity="Filt1",
    match_exp=@core.BoolExp::atom("code", @core.MatchOp::IsNotNull),
  )
  let merged_via_f1 = @core.Entity::merged("MergedViaF1", input_entities=[
    "Filt1", "PlainA",
  ])
  let e_m2 = capture_schema_error(() => {
    @core.Schema::new(entities=[id_ent, filt_1, plain_a, merged_via_f1])
  })
  assert_true(
    e_m2 is Some(@core.SchemaError::InvalidIdentity(entity="IdEnt", ..)),
  )

  // Also test reversed declaration order (MergedEntity listed before IdEnt/Filt1/Filt2)
  let merged_via_f2 = @core.Entity::merged("MergedViaF2", input_entities=[
    "Filt2", "PlainA",
  ])
  let e_m3 = capture_schema_error(() => {
    @core.Schema::new(entities=[merged_via_f2, filt_2, filt_1, plain_a, id_ent])
  })
  assert_true(
    e_m3 is Some(@core.SchemaError::InvalidIdentity(entity="IdEnt", ..)),
  )

  // 3c. Entity.identity included via nested MergedEntity & Filtered(SubMerged) chains rejected
  let sub_merged = @core.Entity::merged("SubMerged", input_entities=[
    "Filt1", "PlainA",
  ])
  let top_merged = @core.Entity::merged("TopMerged", input_entities=[
    "SubMerged", "PlainB",
  ])
  let e_m4 = capture_schema_error(() => {
    @core.Schema::new(entities=[
      top_merged, sub_merged, filt_1, id_ent, plain_a, plain_b,
    ])
  })
  assert_true(
    e_m4 is Some(@core.SchemaError::InvalidIdentity(entity="IdEnt", ..)),
  )

  let filt_sub = @core.Entity::filtered(
    "FiltSub",
    base_entity="SubMerged",
    match_exp=@core.BoolExp::atom("code", @core.MatchOp::IsNotNull),
  )
  let top_via_filt_sub = @core.Entity::merged("TopViaFiltSub", input_entities=[
    "FiltSub", "PlainB",
  ])
  let e_m5 = capture_schema_error(() => {
    @core.Schema::new(entities=[
      top_via_filt_sub, filt_sub, sub_merged, filt_1, id_ent, plain_a, plain_b,
    ])
  })
  assert_true(
    e_m5 is Some(@core.SchemaError::InvalidIdentity(entity="IdEnt", ..)),
  )

  // 3d. Legal twins: FilteredEntity over Entity.identity (without MergedEntity) + unrelated MergedEntity ALLOWED
  let merged_unrelated = @core.Entity::merged("MergedUnrelated", input_entities=[
    "PlainA", "PlainB",
  ])
  let ok_m_schema = @core.Schema::new(entities=[
    id_ent, filt_1, filt_2, plain_a, plain_b, merged_unrelated,
  ])
  assert_true(ok_m_schema.find_entity("MergedUnrelated") is Some(_))
  assert_true(ok_m_schema.find_entity("Filt2") is Some(_))
}

///|
test "[Q08-C2-T1] EventDepSpec.keys and StateTransferSpec.trigger_keys guards across Update/non-Update, invalid paths, unknown roots, and legal twins" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
  ])
  let ticket = @core.Entity::new("Ticket", properties=[
    @core.Property::string("title"),
    @core.Property::string("status"),
    @core.Property::json("meta"),
  ])
  let open_ticket = @core.Entity::filtered(
    "OpenTicket",
    base_entity="Ticket",
    match_exp=@core.BoolExp::atom(
      "status",
      @core.MatchOp::Eq(Json::string("open")),
    ),
  )
  let note = @core.Entity::new("Note", properties=[
    @core.Property::string("body"),
  ])
  let work_item = @core.Entity::merged(
    "WorkItem",
    input_entities=["Ticket", "Note"],
    common_properties=[@core.Property::string("tag")],
  )
  let assignee_rel = @core.Relation::new(
    name=Some("UserTickets"),
    source="User",
    source_property="tickets",
    target="Ticket",
    target_property="assignee",
    cardinality=@core.Cardinality::OneToMany,
    properties=[@core.Property::int("priority")],
  )

  // Helper to build a StateMachine entity property with given mutation_type & trigger_keys
  let mk_sm_entity = fn(
    trigger_record : String,
    trigger_mutation : @core.MutationEventKind,
    trigger_keys : Array[String],
  ) -> @core.Entity {
    @core.Entity::new("SmHost", properties=[
      @core.Property::string(
        "phase",
        computation=Some(
          @core.ComputationSpec::StateMachine(
            @core.StateMachineSpec::new(
              states=[
                @core.StateNodeSpec::new("s0"),
                @core.StateNodeSpec::new("s1"),
              ],
              initial_state="s0",
              transfers=[
                @core.StateTransferSpec::new(
                  current="s0",
                  next="s1",
                  trigger_record~,
                  target_id_path="id",
                  trigger_mutation~,
                  trigger_keys~,
                ),
              ],
            ),
          ),
        ),
      ),
    ])
  }

  // Helper to build an EventTrack Transform entity with given mutation_type & keys
  let mk_tf_entity = fn(
    record_name : String,
    mutation_type : @core.MutationEventKind,
    keys : Array[String],
  ) -> @core.Entity {
    @core.Entity::new(
      "TfOut",
      properties=[@core.Property::string("summary")],
      computation=Some(
        @core.ComputationSpec::Transform({
          track: @core.TransformTrack::EventTrack(event_deps=[
            @core.EventDepSpec::new("ev", record_name, mutation_type~, keys~),
          ]),
          callback_name: "on_ev",
          async_config: None,
        }),
      ),
    )
  }

  // Helper to build a Custom computation dictionary with given event_dep mutation_type & keys
  let mk_custom_dict = fn(
    record_name : String,
    mutation_type : @core.MutationEventKind,
    keys : Array[String],
  ) -> @core.RealDictionary {
    @core.RealDictionary::new(
      "customMetric",
      @core.ScalarType::Int,
      computation=Some(
        @core.ComputationSpec::Custom({
          name: "metric_calc",
          data_deps: [],
          event_deps: [
            @core.EventDepSpec::new("ev", record_name, mutation_type~, keys~),
          ],
          attribute_query: [],
          use_last_value: false,
          async_config: None,
          config: None,
        }),
      ),
    )
  }

  // 1. Non-Update mutation_type with non-empty keys/trigger_keys rejected (Create, Delete, Any)
  for
    bad_kind in [
      @core.MutationEventKind::Create,
      @core.MutationEventKind::Delete,
      @core.MutationEventKind::Any,
    ] {
    let e_sm = capture_schema_error(() => {
      @core.Schema::new(
        entities=[user, ticket, mk_sm_entity("Ticket", bad_kind, ["title"])],
        relations=[assignee_rel],
      )
    })
    assert_true(e_sm is Some(@core.SchemaError::InvalidComputation(..)))

    let e_tf = capture_schema_error(() => {
      @core.Schema::new(
        entities=[user, ticket, mk_tf_entity("Ticket", bad_kind, ["title"])],
        relations=[assignee_rel],
      )
    })
    assert_true(e_tf is Some(@core.SchemaError::InvalidComputation(..)))

    let e_custom = capture_schema_error(() => {
      @core.Schema::new(entities=[user, ticket], relations=[assignee_rel], dictionaries=[
        mk_custom_dict("Ticket", bad_kind, ["title"]),
      ])
    })
    assert_true(e_custom is Some(@core.SchemaError::InvalidComputation(..)))

    // Even on _InteractionEvent_, non-Update with non-empty keys must be rejected
    let e_ie = capture_schema_error(() => {
      @core.Schema::new(entities=[
        mk_sm_entity(@core.interaction_event_entity_name, bad_kind, [
          "payload.ticketId",
        ]),
      ])
    })
    assert_true(e_ie is Some(@core.SchemaError::InvalidComputation(..)))
  }

  // 2. Invalid dotted paths on Update rejected for both EventDepSpec.keys and StateTransferSpec.trigger_keys
  for
    bad_key in [
      "", "meta..priority", ".title", "title.", "1bad", "title; DROP TABLE",
    ] {
    let e_sm_path = capture_schema_error(() => {
      @core.Schema::new(
        entities=[
          user,
          ticket,
          mk_sm_entity("Ticket", @core.MutationEventKind::Update, [bad_key]),
        ],
        relations=[assignee_rel],
      )
    })
    assert_true(e_sm_path is Some(@core.SchemaError::InvalidComputation(..)))

    let e_tf_path = capture_schema_error(() => {
      @core.Schema::new(
        entities=[
          user,
          ticket,
          mk_tf_entity("Ticket", @core.MutationEventKind::Update, [bad_key]),
        ],
        relations=[assignee_rel],
      )
    })
    assert_true(e_tf_path is Some(@core.SchemaError::InvalidComputation(..)))

    // Invalid dotted path on _InteractionEvent_ also rejected
    let e_ie_path = capture_schema_error(() => {
      @core.Schema::new(entities=[
        mk_sm_entity(
          @core.interaction_event_entity_name,
          @core.MutationEventKind::Update,
          [bad_key],
        ),
      ])
    })
    assert_true(e_ie_path is Some(@core.SchemaError::InvalidComputation(..)))
  }

  // 3. Unknown root property on Update rejected with UnknownReference (Entity, dotted JSON root, Relation, second key in list)
  let e_sm_unk = capture_schema_error(() => {
    @core.Schema::new(
      entities=[
        user,
        ticket,
        mk_sm_entity("Ticket", @core.MutationEventKind::Update, [
          "title", "ghost_field",
        ]),
      ],
      relations=[assignee_rel],
    )
  })
  assert_true(
    e_sm_unk
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="StateTransfer",
        ref_kind="Property",
        ref_name="Ticket.ghost_field",
        ..
      ),
    ),
  )

  let e_sm_unk_dotted = capture_schema_error(() => {
    @core.Schema::new(
      entities=[
        user,
        ticket,
        mk_sm_entity("Ticket", @core.MutationEventKind::Update, [
          "ghost_json.priority",
        ]),
      ],
      relations=[assignee_rel],
    )
  })
  assert_true(
    e_sm_unk_dotted
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="StateTransfer",
        ref_kind="Property",
        ref_name="Ticket.ghost_json",
        ..
      ),
    ),
  )

  let e_tf_unk = capture_schema_error(() => {
    @core.Schema::new(
      entities=[
        user,
        ticket,
        mk_tf_entity("Ticket", @core.MutationEventKind::Update, ["titllle"]),
      ],
      relations=[assignee_rel],
    )
  })
  assert_true(
    e_tf_unk
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="EventDepSpec",
        ref_kind="Property",
        ref_name="Ticket.titllle",
        ..
      ),
    ),
  )

  let e_custom_rel_unk = capture_schema_error(() => {
    @core.Schema::new(entities=[user, ticket], relations=[assignee_rel], dictionaries=[
      mk_custom_dict("UserTickets", @core.MutationEventKind::Update, [
        "missing_rel_prop",
      ]),
    ])
  })
  assert_true(
    e_custom_rel_unk
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="EventDepSpec",
        ref_kind="Property",
        ref_name="UserTickets.missing_rel_prop",
        ..
      ),
    ),
  )

  // Unknown property on FilteredEntity rejected
  let e_filt_unk = capture_schema_error(() => {
    @core.Schema::new(
      entities=[
        user,
        ticket,
        open_ticket,
        mk_tf_entity("OpenTicket", @core.MutationEventKind::Update, [
          "nonexistent",
        ]),
      ],
      relations=[assignee_rel],
    )
  })
  assert_true(
    e_filt_unk
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="EventDepSpec",
        ref_kind="Property",
        ref_name="OpenTicket.nonexistent",
        ..
      ),
    ),
  )

  // Global dictionary StateMachine & Relation-attached Transform EventTrack also enforce keys guards
  let bad_dict_sm = @core.RealDictionary::new(
    "globalPhase",
    @core.ScalarType::String,
    computation=Some(
      @core.ComputationSpec::StateMachine(
        @core.StateMachineSpec::new(
          states=[
            @core.StateNodeSpec::new("idle"),
            @core.StateNodeSpec::new("active"),
          ],
          initial_state="idle",
          transfers=[
            @core.StateTransferSpec::new(
              current="idle",
              next="active",
              trigger_record="Ticket",
              target_id_path="id",
              trigger_mutation=@core.MutationEventKind::Update,
              trigger_keys=["no_such_global_key"],
            ),
          ],
        ),
      ),
    ),
  )
  let e_dict_sm = capture_schema_error(() => {
    @core.Schema::new(entities=[user, ticket], dictionaries=[bad_dict_sm])
  })
  assert_true(
    e_dict_sm
    is Some(
      @core.SchemaError::UnknownReference(
        owner_kind="StateTransfer",
        owner_name="globalPhase",
        ref_kind="Property",
        ref_name="Ticket.no_such_global_key",
      ),
    ),
  )

  let bad_rel_tf = @core.Relation::new(
    name=Some("DerivedLinks"),
    source="User",
    source_property="derivedLinks",
    target="Ticket",
    target_property="derivedBy",
    cardinality=@core.Cardinality::ManyToMany,
    computation=Some(
      @core.ComputationSpec::Transform({
        track: @core.TransformTrack::EventTrack(event_deps=[
          @core.EventDepSpec::new(
            "t_create",
            "Ticket",
            mutation_type=@core.MutationEventKind::Create,
            keys=["title"],
          ),
        ]),
        callback_name: "emit_links",
        async_config: None,
      }),
    ),
  )
  let e_rel_tf = capture_schema_error(() => {
    @core.Schema::new(entities=[user, ticket], relations=[bad_rel_tf])
  })
  assert_true(e_rel_tf is Some(@core.SchemaError::InvalidComputation(..)))

  // 4. Legal twins: valid Update keys (scalar, JSON dotted path, relation property,
  // FilteredEntity inherited field, MergedEntity common/input/discriminator field,
  // Relation property, _InteractionEvent_ dotted path, and empty keys on Create/Delete/Any)
  let legal_sm = @core.Entity::new("LegalSmHost", properties=[
    @core.Property::string(
      "phase",
      computation=Some(
        @core.ComputationSpec::StateMachine(
          @core.StateMachineSpec::new(
            states=[
              @core.StateNodeSpec::new("s0"),
              @core.StateNodeSpec::new("s1"),
            ],
            initial_state="s0",
            transfers=[
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record="Ticket",
                target_id_path="id",
                trigger_mutation=@core.MutationEventKind::Update,
                trigger_keys=[
                  "title", "meta.priority", "meta.nested.deep", "assignee", "assignee.name",
                ],
              ),
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record="OpenTicket",
                target_id_path="id",
                trigger_mutation=@core.MutationEventKind::Update,
                trigger_keys=["status", "meta.priority"],
              ),
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record="WorkItem",
                target_id_path="id",
                trigger_mutation=@core.MutationEventKind::Update,
                trigger_keys=["tag", "body", "__type"],
              ),
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record="UserTickets",
                target_id_path="id",
                trigger_mutation=@core.MutationEventKind::Update,
                trigger_keys=["priority", "source", "target"],
              ),
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record=@core.interaction_event_entity_name,
                target_id_path="payload.ticketId",
                trigger_mutation=@core.MutationEventKind::Update,
                trigger_keys=["payload.meta.priority"],
              ),
              // Empty trigger_keys on Create/Delete/Any allowed
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record="Ticket",
                target_id_path="id",
                trigger_mutation=@core.MutationEventKind::Create,
                trigger_keys=[],
              ),
              @core.StateTransferSpec::new(
                current="s0",
                next="s1",
                trigger_record="Ticket",
                target_id_path="id",
                trigger_mutation=@core.MutationEventKind::Delete,
                trigger_keys=[],
              ),
            ],
          ),
        ),
      ),
    ),
  ])
  let legal_tf = mk_tf_entity("Ticket", @core.MutationEventKind::Update, [
    "title", "meta.priority", "assignee",
  ])
  let legal_custom = mk_custom_dict(
    "UserTickets",
    @core.MutationEventKind::Update,
    ["priority"],
  )
  let ok_keys_schema = @core.Schema::new(
    entities=[user, ticket, open_ticket, note, work_item, legal_sm, legal_tf],
    relations=[assignee_rel],
    dictionaries=[legal_custom],
  )
  assert_true(ok_keys_schema.find_entity("LegalSmHost") is Some(_))
  assert_true(ok_keys_schema.find_dictionary("customMetric") is Some(_))
}

///|
test "[Q08-C2-T1] Core declaration guard matrix: reserved fields, duplicate names, structural view cycles, and computation ownership" {
  // 1. Reserved entity & relation fields (_rowId, id, source, target, __type on merged)
  let e_rowid = capture_schema_error(() => {
    @core.Schema::new(entities=[
      @core.Entity::new("E1", properties=[@core.Property::int("_rowId")]),
    ])
  })
  assert_true(
    e_rowid
    is Some(
      @core.SchemaError::InvalidIdentifier(kind="Property", name="_rowId", ..),
    ),
  )

  let u = @core.Entity::new("U", properties=[@core.Property::string("name")])
  let e_rel_target = capture_schema_error(() => {
    @core.Schema::new(entities=[u], relations=[
      @core.Relation::new(
        source="U",
        source_property="r1",
        target="U",
        target_property="r2",
        cardinality=@core.Cardinality::ManyToMany,
        properties=[@core.Property::string("target")],
      ),
    ])
  })
  assert_true(
    e_rel_target
    is Some(
      @core.SchemaError::InvalidIdentifier(kind="Property", name="target", ..),
    ),
  )

  // 2. Duplicate RealDictionary, EventSource, Interaction names
  let e_dup_dict = capture_schema_error(() => {
    @core.Schema::new(dictionaries=[
      @core.RealDictionary::new("counter", @core.ScalarType::Int),
      @core.RealDictionary::new("counter", @core.ScalarType::String),
    ])
  })
  assert_true(
    e_dup_dict
    is Some(
      @core.SchemaError::DuplicateName(kind="RealDictionary", name="counter"),
    ),
  )

  let e_dup_es = capture_schema_error(() => {
    @core.Schema::new(event_sources=[
      @core.EventSource::new("ev1", @core.interaction_event_entity_name),
      @core.EventSource::new("ev1", @core.interaction_event_entity_name),
    ])
  })
  assert_true(
    e_dup_es
    is Some(@core.SchemaError::DuplicateName(kind="EventSource", name="ev1")),
  )

  let e_dup_it = capture_schema_error(() => {
    @core.Schema::new(interactions=[
      @core.Interaction::new(name="doWork", action=@core.Action::new("a1")),
      @core.Interaction::new(name="doWork", action=@core.Action::new("a2")),
    ])
  })
  assert_true(
    e_dup_it
    is Some(@core.SchemaError::DuplicateName(kind="Interaction", name="doWork")),
  )

  // 3. Structural view derivation cycle (MergedEntity <-> MergedEntity & FilteredRelation cycle)
  let m_a = @core.Entity::merged("MA", input_entities=["MB"])
  let m_b = @core.Entity::merged("MB", input_entities=["MA"])
  let e_m_cyc = capture_schema_error(() => {
    @core.Schema::new(entities=[m_a, m_b])
  })
  assert_true(
    e_m_cyc
    is Some(@core.SchemaError::ConflictingDeclaration(kind="Entity", ..)),
  )

  // 4. Conflicting property ownership (default_value + computation) & dictionary (default_value + computation)
  let e_prop_conflict = capture_schema_error(() => {
    @core.Schema::new(entities=[
      u,
      @core.Entity::new("BadProp", properties=[
        @core.Property::new(
          "x",
          @core.PropertyKind::Scalar(@core.ScalarType::Int),
          default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
          computation=Some(
            @core.ComputationSpec::Count(@core.CountSpec::new(record_name="U")),
          ),
        ),
      ]),
    ])
  })
  assert_true(
    e_prop_conflict
    is Some(@core.SchemaError::ConflictingDeclaration(kind="Property", ..)),
  )

  let e_dict_conflict = capture_schema_error(() => {
    @core.Schema::new(entities=[u], dictionaries=[
      @core.RealDictionary::new(
        "badDict",
        @core.ScalarType::Int,
        default_value=Some(@core.DefaultValueSpec::Literal(Json::number(0.0))),
        computation=Some(
          @core.ComputationSpec::Count(@core.CountSpec::new(record_name="U")),
        ),
      ),
    ])
  })
  assert_true(
    e_dict_conflict
    is Some(
      @core.SchemaError::ConflictingDeclaration(kind="RealDictionary", ..),
    ),
  )
}
