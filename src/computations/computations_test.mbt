///|
async test "CountHandle direct incremental delta contract and unimplemented computation operator Unsupported error" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let schema = @core.Schema::new(entities=[post])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let storage = @storage.ERStorage::new(schema, driver.dialect())
  storage.setup(driver)

  let count_spec = @core.CountSpec::new(record_name="Post")
  let count_handle = @computations.CountHandle::new(
    "global_post_count",
    @runtime.ComputationTarget::Global("post_count"),
    count_spec,
  )
  let create_event = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name="Post",
    record_id="rec_1",
  )
  assert_eq(
    @runtime.ComputationHandle::plan_incremental(count_handle, create_event),
    @runtime.IncrementalPlan::Incremental([], true),
  )

  let next_val = @driver.with_transaction(@kernel.Cap::mint(), driver, async fn(
    tx,
  ) {
    let ctx = @runtime.ComputationContext::new(
      @kernel.Cap::mint(),
      storage~,
      tx~,
      now_ms=100L,
    )
    @runtime.ComputationHandle::compute_incremental(
      count_handle,
      ctx,
      create_event,
      None,
      Some(@driver.SqlValue::Int(2L)),
    )
  })
  assert_eq(
    next_val,
    @runtime.ComputationOutput::Value(@driver.SqlValue::Int(3L)),
  )
  assert_eq(count_handle.trace.incremental_count(), 1)
  assert_eq(count_handle.trace.full_recompute_count(), 0)

  let sm_spec = @core.StateMachineSpec::new(
    states=[
      @core.StateNodeSpec::new("draft"),
      @core.StateNodeSpec::new("published"),
    ],
    initial_state="draft",
    transfers=[
      @core.StateTransferSpec::new(
        current="draft",
        next="published",
        trigger_record=@core.interaction_event_entity_name,
        target_id_path="payload.post_id",
      ),
    ],
  )
  let sm_handle = @computations.StateMachineHandle::new(
    "post_status_sm",
    @runtime.ComputationTarget::Property(entity="Post", property="status"),
    sm_spec,
  )
  assert_eq(sm_handle.initial_state(), "draft")
  let controller = @runtime.Controller::new(schema, driver)
  controller.register_computation(@kernel.Cap::mint(), count_handle)
  controller.register_computation(@kernel.Cap::mint(), sm_handle)
  assert_eq(controller.computation_count(), 2)

  // Average is now built-in and resolves cleanly via both build_computation_handle and strict registry
  let avg_handle = @computations.build_computation_handle(
    "avg_likes",
    @runtime.ComputationTarget::Global("avg_likes"),
    @core.ComputationSpec::Average({
      record_name: "Post",
      property_name: None,
      value_field: "likes",
      match_exp: None,
      attribute_query: [],
      callback_name: None,
    }),
  )
  assert_eq(avg_handle.id(), "avg_likes")

  let agg_schema = @core.Schema::new(
    entities=[
      @core.Entity::new("Item", properties=[@core.Property::int("score")]),
    ],
    dictionaries=[
      @core.RealDictionary::new(
        "avg_score",
        @core.ScalarType::Float,
        computation=Some(
          @core.ComputationSpec::Average({
            record_name: "Item",
            property_name: None,
            value_field: "score",
            match_exp: None,
            attribute_query: [],
            callback_name: None,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "every_pos",
        @core.ScalarType::Boolean,
        computation=Some(
          @core.ComputationSpec::Every({
            record_name: "Item",
            property_name: None,
            match_exp: Some(
              @core.BoolExp::atom("score", @core.MatchOp::gt(Json::number(0.0))),
            ),
            attribute_query: ["score"],
            callback_name: None,
            not_empty: false,
          }),
        ),
      ),
      @core.RealDictionary::new(
        "any_high",
        @core.ScalarType::Boolean,
        computation=Some(
          @core.ComputationSpec::Any({
            record_name: "Item",
            property_name: None,
            match_exp: Some(
              @core.BoolExp::atom(
                "score",
                @core.MatchOp::gte(Json::number(100.0)),
              ),
            ),
            attribute_query: ["score"],
            callback_name: None,
          }),
        ),
      ),
    ],
  )
  let agg_reg = @computations.builtin_computation_registry(agg_schema)
  let resolved_agg = agg_reg.resolve_schema_handles(agg_schema, strict=true)
  assert_eq(resolved_agg.length(), 3)

  // ScopedSequence is built-in and resolves cleanly via both
  // build_computation_handle and strict registry (all 12/12 operators zero Unsupported).
  let seq_handle = @computations.build_computation_handle(
    "seq_check",
    @runtime.ComputationTarget::Property(entity="Item", property="seq"),
    @core.ComputationSpec::ScopedSequence(
      @core.ScopedSequenceSpec::new(name="item_seq", scope=[
        @core.ScopedSequenceScopeItem::ScalarScope(
          name="tenant",
          scalar_type=@core.ScalarType::String,
          path="tenant",
        ),
      ]),
    ),
  )
  assert_eq(seq_handle.id(), "seq_check")

  let seq_schema = @core.Schema::new(entities=[
    @core.Entity::new("Item", properties=[
      @core.Property::string("tenant"),
      @core.Property::int(
        "seq",
        nullable=true,
        computation=Some(
          @core.ComputationSpec::ScopedSequence(
            @core.ScopedSequenceSpec::new(name="item_seq", scope=[
              @core.ScopedSequenceScopeItem::ScalarScope(
                name="tenant",
                scalar_type=@core.ScalarType::String,
                path="tenant",
              ),
            ]),
          ),
        ),
      ),
    ]),
  ])
  let seq_reg = @computations.builtin_computation_registry(seq_schema)
  let resolved_seq = seq_reg.resolve_schema_handles(seq_schema, strict=true)
  assert_eq(resolved_seq.length(), 1)
  driver.close()
}

///|
async test "Global Count auto-assembled via registry: unfiltered, 3VL filtered, skip, and rollback zero-drift" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", nullable=true),
  ])
  let total_dict = @core.RealDictionary::new(
    "total_posts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")),
    ),
  )
  let pub_dict = @core.RealDictionary::new(
    "published_posts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Post",
          match_exp=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("published")),
            ),
          ),
        ),
      ),
    ),
  )
  let non_pub_dict = @core.RealDictionary::new(
    "non_published_posts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Post",
          match_exp=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::ne(Json::string("published")),
            ),
          ),
        ),
      ),
    ),
  )
  let create_post = @core.Interaction::new(
    name="CreatePost",
    action=@core.Action::new("createPost", kind=@core.ActionKind::Create),
  )

  let schema = @core.Schema::new(
    entities=[post],
    dictionaries=[total_dict, pub_dict, non_pub_dict],
    interactions=[create_post],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)

  controller.register_action("CreatePost", async fn(wctx, ictx) {
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set(
      "title",
      ictx.payload.get("title").unwrap_or(@driver.SqlValue::Text("untitled")),
    )
    match ictx.payload.get("status") {
      Some(v) => data.set("status", v)
      None => ()
    }
    let _ = wctx.create_fact("Post", data)
    if ictx.payload.get("fail") == Some(@driver.SqlValue::Bool(true)) {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="CreatePost",
        message="injected rollback after fact creation",
      )
    }
  })

  controller.setup()

  let total_trace = tracer.get("global:total_posts").unwrap()
  let pub_trace = tracer.get("global:published_posts").unwrap()
  let non_pub_trace = tracer.get("global:non_published_posts").unwrap()

  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("non_published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(total_trace.full_recompute_count(), 1)
  assert_eq(pub_trace.full_recompute_count(), 1)
  assert_eq(non_pub_trace.full_recompute_count(), 1)

  // Create 4 posts: 2 draft, 1 published, 1 NULL status
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("d1")),
        ("status", @driver.SqlValue::Text("draft")),
      ]),
    )
  let p2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("d2")),
        ("status", @driver.SqlValue::Text("draft")),
      ]),
    )
  let p3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("pub1")),
        ("status", @driver.SqlValue::Text("published")),
      ]),
    )
  let p4 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([("title", @driver.SqlValue::Text("null_status"))]),
    )

  // SQL 3VL: status <> 'published' excludes NULL status!
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("non_published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(total_trace.incremental_count(), 4)
  assert_eq(pub_trace.incremental_count(), 1)
  assert_eq(non_pub_trace.incremental_count(), 2)
  // ZERO full recomputations after initial setup!
  assert_eq(total_trace.full_recompute_count(), 1)
  assert_eq(pub_trace.full_recompute_count(), 1)
  assert_eq(non_pub_trace.full_recompute_count(), 1)

  // Unrelated update (title only) must Skip across all 3 counts
  let total_skips_before = total_trace.skip_count()
  let pub_skips_before = pub_trace.skip_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1.id().unwrap())),
      Map([("title", @driver.SqlValue::Text("d1-renamed"))]),
    )
  assert_true(total_trace.skip_count() > total_skips_before)
  assert_true(pub_trace.skip_count() > pub_skips_before)
  assert_eq(total_trace.incremental_count(), 4)
  assert_eq(total_trace.full_recompute_count(), 1)
  assert_eq(pub_trace.full_recompute_count(), 1)

  // Filter boundary transitions: draft -> published, NULL -> draft, published -> archived
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1.id().unwrap())),
      Map([("status", @driver.SqlValue::Text("published"))]),
    )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller.get_global_value("non_published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p4.id().unwrap())),
      Map([("status", @driver.SqlValue::Text("draft"))]),
    )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller.get_global_value("non_published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p3.id().unwrap())),
      Map([("status", @driver.SqlValue::Text("archived"))]),
    )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("non_published_posts"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(pub_trace.full_recompute_count(), 1)
  assert_eq(non_pub_trace.full_recompute_count(), 1)

  // Transaction rollback must not cause any drift on subsequent incremental writes
  let fail_payload : Map[String, @driver.SqlValue] = Map([
    ("title", @driver.SqlValue::Text("should_rollback")),
    ("status", @driver.SqlValue::Text("published")),
    ("fail", @driver.SqlValue::Bool(true)),
  ])
  let mut saw_fail = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(payload=fail_payload),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => saw_fail = true
    _ => ()
  }
  assert_true(saw_fail)
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(4L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Subsequent valid dispatch increments from rolled-back DB state (4 -> 5, 1 -> 2)
  let ok_payload : Map[String, @driver.SqlValue] = Map([
    ("title", @driver.SqlValue::Text("after_rollback")),
    ("status", @driver.SqlValue::Text("published")),
  ])
  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(payload=ok_payload),
  )
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(5L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Delete a draft post and a published post
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2.id().unwrap())),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1.id().unwrap())),
    )
  assert_eq(
    controller.get_global_value("total_posts"),
    Some(@driver.SqlValue::Int(3L)),
  )
  assert_eq(
    controller.get_global_value("published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller.get_global_value("non_published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Verify exact equivalence against authoritative storage queries and zero extra full recomputes
  let all_rows = controller.find_records("Post")
  let pub_rows = controller.find_records(
    "Post",
    match_exp=@storage.MatchExp::Eq(
      "status",
      @driver.SqlValue::Text("published"),
    ),
  )
  let non_pub_rows = controller.find_records(
    "Post",
    match_exp=@storage.MatchExp::Ne(
      "status",
      @driver.SqlValue::Text("published"),
    ),
  )
  assert_eq(all_rows.length(), 3)
  assert_eq(pub_rows.length(), 1)
  assert_eq(non_pub_rows.length(), 2)
  assert_eq(total_trace.full_recompute_count(), 1)
  assert_eq(pub_trace.full_recompute_count(), 1)
  assert_eq(non_pub_trace.full_recompute_count(), 1)
  assert_true(total_trace.incremental_count() >= 7)
  assert_true(pub_trace.incremental_count() >= 5)

  driver.close()
}

///|
async test "Property Count on ManyToOne and OneToMany inline FK relations: incremental CRUD, FK rebind, unlink, and rollback" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "post_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Post", property_name=Some("posts")),
        ),
      ),
    ),
    @core.Property::int(
      "published_post_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Post",
            property_name=Some("posts"),
            match_exp=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::eq(Json::string("published")),
              ),
            ),
          ),
        ),
      ),
    ),
  ])
  let category = @core.Entity::new("Category", properties=[
    @core.Property::string("label"),
    @core.Property::int(
      "post_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(record_name="Post", property_name=Some("posts")),
        ),
      ),
    ),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status"),
  ])
  let user_posts = @core.Relation::new(
    name=Some("UserPosts"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let cat_posts = @core.Relation::new(
    name=Some("CategoryPosts"),
    source="Category",
    source_property="posts",
    target="Post",
    target_property="category",
    cardinality=@core.Cardinality::OneToMany,
  )
  let add_post_ix = @core.Interaction::new(
    name="AddPost",
    action=@core.Action::new("addPost", kind=@core.ActionKind::Create),
  )

  let schema = @core.Schema::new(
    entities=[user, category, post],
    relations=[user_posts, cat_posts],
    interactions=[add_post_ix],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let controller = @runtime.Controller::new(schema, driver)
  let tracer = @computations.ExecutionTraceBook::new()
  @computations.register_builtin_computations_on_controller(
    controller,
    tracer=Some(tracer),
  )

  controller.register_action("AddPost", async fn(wctx, ictx) {
    let data : Map[String, @driver.SqlValue] = Map([
      (
        "title",
        ictx.payload.get("title").unwrap_or(@driver.SqlValue::Text("p")),
      ),
      (
        "status",
        ictx.payload.get("status").unwrap_or(@driver.SqlValue::Text("draft")),
      ),
      ("author", ictx.payload.get("author").unwrap_or(@driver.SqlValue::Null)),
      (
        "category",
        ictx.payload.get("category").unwrap_or(@driver.SqlValue::Null),
      ),
    ])
    let _ = wctx.create_fact("Post", data)
    if ictx.payload.get("abort") == Some(@driver.SqlValue::Bool(true)) {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="AddPost",
        message="abort tx to test rollback",
      )
    }
  })

  controller.setup()

  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let u2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let c1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Category", Map([("label", @driver.SqlValue::Text("Tech"))]))
  let u1_id = u1.id().unwrap()
  let u2_id = u2.id().unwrap()
  let c1_id = c1.id().unwrap()

  let user_cnt_trace = tracer.get("User.post_count").unwrap()
  let user_pub_trace = tracer.get("User.published_post_count").unwrap()
  let cat_cnt_trace = tracer.get("Category.post_count").unwrap()

  // Phase A initialized u1, u2, c1 to 0
  let full_user_after_init = user_cnt_trace.full_recompute_count()
  let full_pub_after_init = user_pub_trace.full_recompute_count()
  let full_cat_after_init = cat_cnt_trace.full_recompute_count()
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Create posts: p1 (u1, c1, draft), p2 (u1, c1, published), p3 (u2, null cat, published)
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("P1")),
        ("status", @driver.SqlValue::Text("draft")),
        ("author", @driver.SqlValue::Text(u1_id)),
        ("category", @driver.SqlValue::Text(c1_id)),
      ]),
    )
  let p2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("P2")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text(u1_id)),
        ("category", @driver.SqlValue::Text(c1_id)),
      ]),
    )
  let p3 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("P3")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text(u2_id)),
      ]),
    )

  let u1_rec = controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  let u2_rec = controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
    )
    .unwrap()
  let c1_rec = controller
    .find_one(
      "Category",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
  assert_eq(u1_rec.get("post_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(u1_rec.get("published_post_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(u2_rec.get("post_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(u2_rec.get("published_post_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(c1_rec.get("post_count"), Some(@driver.SqlValue::Int(2L)))

  // Strictly incremental: ZERO additional full recomputes!
  assert_eq(user_cnt_trace.full_recompute_count(), full_user_after_init)
  assert_eq(user_pub_trace.full_recompute_count(), full_pub_after_init)
  assert_eq(cat_cnt_trace.full_recompute_count(), full_cat_after_init)
  assert_eq(user_cnt_trace.incremental_count(), 3)
  assert_eq(user_pub_trace.incremental_count(), 2)
  assert_eq(cat_cnt_trace.incremental_count(), 2)

  // Unrelated field update (title) must Skip
  let skips_before = user_cnt_trace.skip_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1.id().unwrap())),
      Map([("title", @driver.SqlValue::Text("P1-edited"))]),
    )
  assert_true(user_cnt_trace.skip_count() > skips_before)
  assert_eq(user_cnt_trace.incremental_count(), 3)

  // Rebind FK + flip status simultaneously: p1 moves from u1(draft) -> u2(published)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1.id().unwrap())),
      Map([
        ("author", @driver.SqlValue::Text(u2_id)),
        ("status", @driver.SqlValue::Text("published")),
      ]),
    )
  let u1_after_rebind = controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
  let u2_after_rebind = controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
    )
    .unwrap()
  // u1: 2 -> 1 total, 1 -> 1 published; u2: 1 -> 2 total, 1 -> 2 published
  assert_eq(u1_after_rebind.get("post_count"), Some(@driver.SqlValue::Int(1L)))
  assert_eq(
    u1_after_rebind.get("published_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(u2_after_rebind.get("post_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(
    u2_after_rebind.get("published_post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Unlink via delete_relation and relink via create_relation on inline FK
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("UserPosts", p2.id().unwrap(), u1_id)
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("published_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("UserPosts", p2.id().unwrap(), u1_id)
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("published_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Rollback after creating a post for u1 & c1: counts must stay unchanged and next write must not drift
  let mut saw_abort = false
  try {
    let _ = controller.dispatch(
      "AddPost",
      @runtime.InteractionContext::new(
        payload=Map([
          ("title", @driver.SqlValue::Text("Aborted")),
          ("status", @driver.SqlValue::Text("published")),
          ("author", @driver.SqlValue::Text(u1_id)),
          ("category", @driver.SqlValue::Text(c1_id)),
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
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "Category",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Commit another post for u1 & c1 -> increments cleanly from DB baseline (1 -> 2, 2 -> 3)
  let _ = controller.dispatch(
    "AddPost",
    @runtime.InteractionContext::new(
      payload=Map([
        ("title", @driver.SqlValue::Text("Committed")),
        ("status", @driver.SqlValue::Text("published")),
        ("author", @driver.SqlValue::Text(u1_id)),
        ("category", @driver.SqlValue::Text(c1_id)),
      ]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("published_post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller
    .find_one(
      "Category",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(c1_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Delete p3 -> u2 decrements 2 -> 1
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p3.id().unwrap())),
    )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
    )
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Confirm ZERO full recomputations occurred during the entire CRUD/rebind/unlink/rollback workflow
  assert_eq(user_cnt_trace.full_recompute_count(), full_user_after_init)
  assert_eq(user_pub_trace.full_recompute_count(), full_pub_after_init)
  assert_eq(cat_cnt_trace.full_recompute_count(), full_cat_after_init)
  assert_true(user_cnt_trace.incremental_count() >= 8)

  driver.close()
}

///|
async test "Property Count on ManyToMany join-table relations: incremental links, target filter, symmetric friends, and cascade cleanup" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "liked_post_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="UserLikesPost",
            property_name=Some("liked_posts"),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "liked_published_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Post",
            property_name=Some("liked_posts"),
            match_exp=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::eq(Json::string("published")),
              ),
            ),
          ),
        ),
      ),
    ),
    @core.Property::int(
      "friend_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="UserFriends",
            property_name=Some("friends"),
          ),
        ),
      ),
    ),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status"),
    @core.Property::int(
      "liker_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="UserLikesPost",
            property_name=Some("likers"),
          ),
        ),
      ),
    ),
  ])
  let likes = @core.Relation::new(
    name=Some("UserLikesPost"),
    source="User",
    source_property="liked_posts",
    target="Post",
    target_property="likers",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let friends = @core.Relation::new(
    name=Some("UserFriends"),
    source="User",
    source_property="friends",
    target="User",
    target_property="friends",
    cardinality=@core.Cardinality::ManyToMany,
    is_symmetric=true,
  )
  let total_likes = @core.RealDictionary::new(
    "total_likes",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(record_name="UserLikesPost"),
      ),
    ),
  )

  let schema = @core.Schema::new(
    entities=[user, post],
    relations=[likes, friends],
    dictionaries=[total_likes],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let u2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Draft")),
        ("status", @driver.SqlValue::Text("draft")),
      ]),
    )
  let p2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Live")),
        ("status", @driver.SqlValue::Text("published")),
      ]),
    )
  let u1_id = u1.id().unwrap()
  let u2_id = u2.id().unwrap()
  let p1_id = p1.id().unwrap()
  let p2_id = p2.id().unwrap()

  let liked_trace = tracer.get("User.liked_post_count").unwrap()
  let liker_trace = tracer.get("Post.liker_count").unwrap()
  let friend_trace = tracer.get("User.friend_count").unwrap()
  let liked_pub_trace = tracer.get("User.liked_published_count").unwrap()
  let liked_full_base = liked_trace.full_recompute_count()
  let liker_full_base = liker_trace.full_recompute_count()
  let friend_full_base = friend_trace.full_recompute_count()

  // Alice likes both p1 (draft) and p2 (published); Bob likes p2
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("UserLikesPost", u1_id, p1_id)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("UserLikesPost", u1_id, p2_id)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("UserLikesPost", u2_id, p2_id)

  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("liked_post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("liked_published_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
    .get("liker_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(
    controller.get_global_value("total_likes"),
    Some(@driver.SqlValue::Int(3L)),
  )

  // Publish p1 -> Alice's liked_published_count increases 1 -> 2
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("status", @driver.SqlValue::Text("published"))]),
    )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("liked_published_count"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Unrelated title update on p1 must Skip target-filtered count
  let pub_skips_before = liked_pub_trace.skip_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("title", @driver.SqlValue::Text("Draft-Now-Live"))]),
    )
  assert_true(liked_pub_trace.skip_count() > pub_skips_before)

  // Delete p2 -> storage cleans up both UserLikesPost rows and triggers incremental decrements!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("liked_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
    )
    .unwrap()
    .get("liked_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("total_likes"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Symmetric friend relation: create (u1, u2) increments both; delete (u2, u1) decrements both
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("UserFriends", u1_id, u2_id)
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("friend_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
    )
    .unwrap()
    .get("friend_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("UserFriends", u2_id, u1_id)
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
    )
    .unwrap()
    .get("friend_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u2_id)),
    )
    .unwrap()
    .get("friend_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Unfiltered ManyToMany counts stayed 100% incremental with zero extra full recomputes
  assert_eq(liked_trace.full_recompute_count(), liked_full_base)
  assert_eq(liker_trace.full_recompute_count(), liker_full_base)
  assert_eq(friend_trace.full_recompute_count(), friend_full_base)
  assert_true(liked_trace.incremental_count() >= 5)
  assert_true(friend_trace.incremental_count() == 4)

  driver.close()
}

///|
async test "Count nested relation filter and custom callback fall back to FullRecompute cleanly" {
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::string("role"),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let rel = @core.Relation::new(
    name=Some("PostAuthor"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let admin_posts = @core.RealDictionary::new(
    "admin_post_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Post",
          match_exp=Some(
            @core.BoolExp::atom(
              "author.role",
              @core.MatchOp::eq(Json::string("admin")),
            ),
          ),
        ),
      ),
    ),
  )
  let long_posts = @core.RealDictionary::new(
    "long_title_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Post",
          callback_name=Some("is_long_title"),
        ),
      ),
    ),
  )

  let schema = @core.Schema::new(entities=[user, post], relations=[rel], dictionaries=[
    admin_posts, long_posts,
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tracer = @computations.ExecutionTraceBook::new()
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_count_predicate("is_long_title", fn(rec) {
    match rec.get("title") {
      Some(@driver.SqlValue::Text(t)) => t.length() >= 10
      _ => false
    }
  })
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
    callbacks=Some(callbacks),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "User",
      Map([
        ("name", @driver.SqlValue::Text("Alice")),
        ("role", @driver.SqlValue::Text("member")),
      ]),
    )
  let u1_id = u1.id().unwrap()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Short")),
        ("author", @driver.SqlValue::Text(u1_id)),
      ]),
    )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("VeryLongTitleHere")),
        ("author", @driver.SqlValue::Text(u1_id)),
      ]),
    )

  assert_eq(
    controller.get_global_value("admin_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller.get_global_value("long_title_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  let admin_trace = tracer.get("global:admin_post_count").unwrap()
  let skips_before = admin_trace.skip_count()
  // Updating User.name (unrelated to author.role) skips!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("name", @driver.SqlValue::Text("Alice-Renamed"))]),
    )
  assert_true(admin_trace.skip_count() > skips_before)

  // Promoting User.role to "admin" triggers FullRecompute and updates admin_post_count -> 2!
  let full_before = admin_trace.full_recompute_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u1_id)),
      Map([("role", @driver.SqlValue::Text("admin"))]),
    )
  assert_eq(
    controller.get_global_value("admin_post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_true(admin_trace.full_recompute_count() > full_before)

  driver.close()
}

///|
async test "StateMachine property lifecycle: initialization, multi-step flow, illegal transition rejection, no double-step, and rollback" {
  let status_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("pending_review"),
        @core.StateNodeSpec::new("published"),
        @core.StateNodeSpec::new("rejected"),
        @core.StateNodeSpec::new("archived"),
      ],
      initial_state="draft",
      transfers=[
        @core.StateTransferSpec::new(
          current="draft",
          next="pending_review",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.post_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("SubmitPost")),
            ),
          ),
        ),
        @core.StateTransferSpec::new(
          current="pending_review",
          next="published",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.post_id",
          trigger_match=Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::eq(Json::string("ReviewPost")),
              ),
              @core.BoolExp::atom(
                "payload.decision",
                @core.MatchOp::eq(Json::string("approve")),
              ),
            ),
          ),
        ),
        @core.StateTransferSpec::new(
          current="pending_review",
          next="rejected",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.post_id",
          trigger_match=Some(
            @core.BoolExp::and_(
              @core.BoolExp::atom(
                "interaction_name",
                @core.MatchOp::eq(Json::string("ReviewPost")),
              ),
              @core.BoolExp::atom(
                "payload.decision",
                @core.MatchOp::eq(Json::string("reject")),
              ),
            ),
          ),
        ),
        @core.StateTransferSpec::new(
          current="rejected",
          next="draft",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.post_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ReopenPost")),
            ),
          ),
        ),
        @core.StateTransferSpec::new(
          current="published",
          next="archived",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.post_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ArchivePost")),
            ),
          ),
        ),
        // Same-trigger multi-step guard: AdvanceStep should only advance ONE hop per dispatch
        @core.StateTransferSpec::new(
          current="draft",
          next="pending_review",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.post_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("AdvanceStep")),
            ),
          ),
        ),
        @core.StateTransferSpec::new(
          current="pending_review",
          next="published",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.post_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("AdvanceStep")),
            ),
          ),
        ),
      ],
    ),
  )

  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    @core.Property::int(
      "published_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Post",
            property_name=Some("posts"),
            match_exp=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::eq(Json::string("published")),
              ),
            ),
          ),
        ),
      ),
    ),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", computation=Some(status_sm)),
  ])
  let rel = @core.Relation::new(
    name=Some("UserPosts"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let global_pub = @core.RealDictionary::new(
    "global_published_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Post",
          match_exp=Some(
            @core.BoolExp::atom(
              "status",
              @core.MatchOp::eq(Json::string("published")),
            ),
          ),
        ),
      ),
    ),
  )

  let interactions = [
    @core.Interaction::new(
      name="CreatePost",
      action=@core.Action::new("createPost", kind=@core.ActionKind::Create),
    ),
    @core.Interaction::new(
      name="SubmitPost",
      action=@core.Action::new(
        "submitPost",
        kind=@core.ActionKind::Custom("submitPost"),
      ),
    ),
    @core.Interaction::new(
      name="ReviewPost",
      action=@core.Action::new(
        "reviewPost",
        kind=@core.ActionKind::Custom("reviewPost"),
      ),
    ),
    @core.Interaction::new(
      name="ReopenPost",
      action=@core.Action::new(
        "reopenPost",
        kind=@core.ActionKind::Custom("reopenPost"),
      ),
    ),
    @core.Interaction::new(
      name="ArchivePost",
      action=@core.Action::new(
        "archivePost",
        kind=@core.ActionKind::Custom("archivePost"),
      ),
    ),
    @core.Interaction::new(
      name="AdvanceStep",
      action=@core.Action::new(
        "advanceStep",
        kind=@core.ActionKind::Custom("advanceStep"),
      ),
    ),
  ]

  let schema = @core.Schema::new(
    entities=[user, post],
    relations=[rel],
    dictionaries=[global_pub],
    interactions~,
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)

  controller.register_action("CreatePost", async fn(wctx, ictx) {
    let _ = wctx.create_fact(
      "Post",
      Map([
        ("title", ictx.payload.get("title").unwrap()),
        ("author", ictx.payload.get("author").unwrap()),
      ]),
    )
  })
  controller.register_action("ArchivePost", async fn(wctx, ictx) {
    let _ = wctx.find_records("Post")
    if ictx.payload.get("abort") == Some(@driver.SqlValue::Bool(true)) {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="ArchivePost",
        message="abort archive transition",
      )
    }
  })

  controller.setup()

  let author = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let author_id = author.id().unwrap()

  let _ = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(
      payload=Map([
        ("title", @driver.SqlValue::Text("Hello SM")),
        ("author", @driver.SqlValue::Text(author_id)),
      ]),
    ),
  )
  let posts = controller.find_records("Post")
  assert_eq(posts.length(), 1)
  let post_id = posts[0].id().unwrap()

  let sm_trace = tracer.get("Post.status").unwrap()
  let user_pub_trace = tracer.get("User.published_count").unwrap()
  let global_pub_trace = tracer.get("global:global_published_count").unwrap()
  let user_pub_full_base = user_pub_trace.full_recompute_count()
  let global_pub_full_base = global_pub_trace.full_recompute_count()

  // Initial state is "draft"
  assert_eq(posts[0].get("status"), Some(@driver.SqlValue::Text("draft")))
  assert_eq(
    controller.get_global_value("global_published_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Illegal transitions from "draft" must be skipped/rejected
  let sm_inc_before = sm_trace.incremental_count()
  let sm_skip_before = sm_trace.skip_count()
  let _ = controller.dispatch(
    "ReviewPost",
    @runtime.InteractionContext::new(
      payload=Map([
        ("post_id", @driver.SqlValue::Text(post_id)),
        ("decision", @driver.SqlValue::Text("approve")),
      ]),
    ),
  )
  let _ = controller.dispatch(
    "ArchivePost",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  // Non-existent record ID must also skip cleanly without counting as a transition
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text("ghost_post_999"))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )
  assert_eq(sm_trace.incremental_count(), sm_inc_before)
  assert_true(sm_trace.skip_count() >= sm_skip_before + 3)

  // Legal multi-step: draft -> pending_review -> rejected -> draft -> pending_review -> published
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending_review")),
  )

  // Unmatched payload decision must skip
  let _ = controller.dispatch(
    "ReviewPost",
    @runtime.InteractionContext::new(
      payload=Map([
        ("post_id", @driver.SqlValue::Text(post_id)),
        ("decision", @driver.SqlValue::Text("abstain")),
      ]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending_review")),
  )

  let _ = controller.dispatch(
    "ReviewPost",
    @runtime.InteractionContext::new(
      payload=Map([
        ("post_id", @driver.SqlValue::Text(post_id)),
        ("decision", @driver.SqlValue::Text("reject")),
      ]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("rejected")),
  )

  let _ = controller.dispatch(
    "ReopenPost",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )

  // Same-trigger AdvanceStep: first dispatch moves draft -> pending_review (NOT straight to published!)
  let _ = controller.dispatch(
    "AdvanceStep",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending_review")),
  )
  assert_eq(
    controller.get_global_value("global_published_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Second AdvanceStep moves pending_review -> published AND cascades to both Counts incrementally!
  let _ = controller.dispatch(
    "AdvanceStep",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("published")),
  )
  assert_eq(
    controller.get_global_value("global_published_count"),
    Some(@driver.SqlValue::Int(1L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(author_id)),
    )
    .unwrap()
    .get("published_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Rollback during ArchivePost must keep status="published" and published_count=1
  let mut saw_abort = false
  try {
    let _ = controller.dispatch(
      "ArchivePost",
      @runtime.InteractionContext::new(
        payload=Map([
          ("post_id", @driver.SqlValue::Text(post_id)),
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
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("published")),
  )
  assert_eq(
    controller.get_global_value("global_published_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Valid ArchivePost moves published -> archived and decrements both Counts back to 0 incrementally!
  let _ = controller.dispatch(
    "ArchivePost",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("archived")),
  )
  assert_eq(
    controller.get_global_value("global_published_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller
    .find_one(
      "User",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(author_id)),
    )
    .unwrap()
    .get("published_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Terminal state "archived" rejects further SubmitPost / AdvanceStep
  let _ = controller.dispatch(
    "SubmitPost",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  let _ = controller.dispatch(
    "AdvanceStep",
    @runtime.InteractionContext::new(
      payload=Map([("post_id", @driver.SqlValue::Text(post_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(post_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("archived")),
  )

  // Downstream Counts updated purely incrementally with ZERO full recomputes
  assert_eq(user_pub_trace.full_recompute_count(), user_pub_full_base)
  assert_eq(global_pub_trace.full_recompute_count(), global_pub_full_base)
  assert_eq(user_pub_trace.incremental_count(), 2)
  assert_eq(global_pub_trace.incremental_count(), 2)
  assert_eq(sm_trace.incremental_count(), 6)

  driver.close()
}

///|
async test "StateMachine trigger_keys, compute_value, compute_target, and Global StateMachine" {
  let flag_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new(
          "inactive",
          compute_value_name=Some("val_inactive"),
        ),
        @core.StateNodeSpec::new(
          "active",
          compute_value_name=Some("val_active"),
        ),
      ],
      initial_state="inactive",
      transfers=[
        @core.StateTransferSpec::new(
          current="inactive",
          next="active",
          trigger_record="Task",
          trigger_mutation=@core.MutationEventKind::Update,
          trigger_keys=["assignee"],
          trigger_match=Some(
            @core.BoolExp::atom("assignee", @core.MatchOp::IsNotNull),
          ),
          target_id_path="id",
          compute_target_name=Some("target_self"),
        ),
      ],
    ),
  )
  let global_mode_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("normal"),
        @core.StateNodeSpec::new("maintenance"),
      ],
      initial_state="normal",
      transfers=[
        @core.StateTransferSpec::new(
          current="normal",
          next="maintenance",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("EnterMaintenance")),
            ),
          ),
        ),
        @core.StateTransferSpec::new(
          current="maintenance",
          next="normal",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ExitMaintenance")),
            ),
          ),
        ),
      ],
    ),
  )

  let task = @core.Entity::new("Task", properties=[
    @core.Property::string("title"),
    @core.Property::string("assignee", nullable=true),
    @core.Property::boolean("is_active", computation=Some(flag_sm)),
  ])
  let sys_mode = @core.RealDictionary::new(
    "system_mode",
    @core.ScalarType::String,
    computation=Some(global_mode_sm),
  )
  let enter_m = @core.Interaction::new(
    name="EnterMaintenance",
    action=@core.Action::new(
      "enterMaintenance",
      kind=@core.ActionKind::Custom("enterMaintenance"),
    ),
  )
  let exit_m = @core.Interaction::new(
    name="ExitMaintenance",
    action=@core.Action::new(
      "exitMaintenance",
      kind=@core.ActionKind::Custom("exitMaintenance"),
    ),
  )

  let schema = @core.Schema::new(entities=[task], dictionaries=[sys_mode], interactions=[
    enter_m, exit_m,
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let callbacks = @computations.ComputationCallbacks::new()
  callbacks.register_state_value("val_inactive", fn(_prev, _ev) {
    @driver.SqlValue::Bool(false)
  })
  callbacks.register_state_value("val_active", fn(_prev, _ev) {
    @driver.SqlValue::Bool(true)
  })
  callbacks.register_state_target("target_self", async fn(
    ctx,
    ev,
  ) raise @runtime.RuntimeError {
    match
      ctx.find_one(
        "Task",
        @storage.MatchExp::Eq("id", @driver.SqlValue::Text(ev.record_id)),
      ) {
      Some(rec) =>
        match rec.id() {
          Some(rid) => [rid]
          None => []
        }
      None => []
    }
  })
  let registry = @computations.builtin_computation_registry(
    schema,
    callbacks=Some(callbacks),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  // Global StateMachine initializes to "normal", rejects ExitMaintenance, allows EnterMaintenance -> ExitMaintenance
  assert_eq(
    controller.get_global_value("system_mode"),
    Some(@driver.SqlValue::Text("normal")),
  )
  let _ = controller.dispatch(
    "ExitMaintenance",
    @runtime.InteractionContext::new(),
  )
  assert_eq(
    controller.get_global_value("system_mode"),
    Some(@driver.SqlValue::Text("normal")),
  )
  let _ = controller.dispatch(
    "EnterMaintenance",
    @runtime.InteractionContext::new(),
  )
  assert_eq(
    controller.get_global_value("system_mode"),
    Some(@driver.SqlValue::Text("maintenance")),
  )
  let _ = controller.dispatch(
    "ExitMaintenance",
    @runtime.InteractionContext::new(),
  )
  assert_eq(
    controller.get_global_value("system_mode"),
    Some(@driver.SqlValue::Text("normal")),
  )

  // Task.is_active initializes via compute_value("val_inactive") -> Bool(false)
  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Task",
      Map([("title", @driver.SqlValue::Text("Write tests"))]),
    )
  let t1_id = t1.id().unwrap()
  assert_eq(
    controller
    .find_one(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("is_active"),
    Some(@driver.SqlValue::Bool(false)),
  )

  // Updating title does NOT match trigger_keys=["assignee"] -> remains Bool(false)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("title", @driver.SqlValue::Text("Write more tests"))]),
    )
  assert_eq(
    controller
    .find_one(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("is_active"),
    Some(@driver.SqlValue::Bool(false)),
  )

  // Updating assignee triggers transition inactive -> active via compute_value("val_active") -> Bool(true)
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("assignee", @driver.SqlValue::Text("bob"))]),
    )
  assert_eq(
    controller
    .find_one(
      "Task",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
    )
    .unwrap()
    .get("is_active"),
    Some(@driver.SqlValue::Bool(true)),
  )

  driver.close()
}

///|
async test "Same-transaction host+child creation avoids double counting and StateMachine routes distinct target_id_paths on one event" {
  let swap_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("draft"),
        @core.StateNodeSpec::new("promoted"),
        @core.StateNodeSpec::new("superseded"),
      ],
      initial_state="draft",
      transfers=[
        @core.StateTransferSpec::new(
          current="draft",
          next="promoted",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.new_post_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ReplacePost")),
            ),
          ),
        ),
        @core.StateTransferSpec::new(
          current="promoted",
          next="superseded",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.old_post_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ReplacePost")),
            ),
          ),
        ),
      ],
    ),
  )
  let user = @core.Entity::new("User", properties=[
    @core.Property::string("name"),
    // Also verifies CountSpec using relation name as record_name for InlineForeignKey
    @core.Property::int(
      "post_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="UserPosts",
            property_name=Some("posts"),
          ),
        ),
      ),
    ),
  ])
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", computation=Some(swap_sm)),
  ])
  let rel = @core.Relation::new(
    name=Some("UserPosts"),
    source="Post",
    source_property="author",
    target="User",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToOne,
  )
  let onboard_ix = @core.Interaction::new(
    name="OnboardWithPost",
    action=@core.Action::new("onboardWithPost", kind=@core.ActionKind::Create),
  )
  let replace_ix = @core.Interaction::new(
    name="ReplacePost",
    action=@core.Action::new(
      "replacePost",
      kind=@core.ActionKind::Custom("replacePost"),
    ),
  )

  let schema = @core.Schema::new(entities=[user, post], relations=[rel], interactions=[
    onboard_ix, replace_ix,
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)

  controller.register_action("OnboardWithPost", async fn(wctx, ictx) {
    let u = wctx.create_fact(
      "User",
      Map([("name", ictx.payload.get("name").unwrap())]),
    )
    let _ = wctx.create_fact(
      "Post",
      Map([
        ("title", ictx.payload.get("title").unwrap()),
        ("author", @driver.SqlValue::Text(u.id().unwrap())),
      ]),
    )
  })
  controller.setup()

  // Same-transaction creation of User + first Post must produce post_count == 1 (never double-counted to 2)
  let _ = controller.dispatch(
    "OnboardWithPost",
    @runtime.InteractionContext::new(
      payload=Map([
        ("name", @driver.SqlValue::Text("Carol")),
        ("title", @driver.SqlValue::Text("First")),
      ]),
    ),
  )
  let users = controller.find_records("User")
  assert_eq(users.length(), 1)
  let u_id = users[0].id().unwrap()
  assert_eq(users[0].get("post_count"), Some(@driver.SqlValue::Int(1L)))

  let posts1 = controller.find_records("Post")
  let p1_id = posts1[0].id().unwrap()
  assert_eq(posts1[0].get("status"), Some(@driver.SqlValue::Text("draft")))

  // Subsequent Post increments cleanly 1 -> 2 via Incremental (zero extra full recomputes)
  let cnt_trace = tracer.get("User.post_count").unwrap()
  let full_after_onboard = cnt_trace.full_recompute_count()
  let p2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Second")),
        ("author", @driver.SqlValue::Text(u_id)),
      ]),
    )
  let p2_id = p2.id().unwrap()
  assert_eq(
    controller
    .find_one("User", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(u_id)))
    .unwrap()
    .get("post_count"),
    Some(@driver.SqlValue::Int(2L)),
  )
  assert_eq(cnt_trace.full_recompute_count(), full_after_onboard)
  assert_eq(cnt_trace.incremental_count(), 1)

  // First promote p1 (new_post_id = p1_id, old_post_id omitted)
  let _ = controller.dispatch(
    "ReplacePost",
    @runtime.InteractionContext::new(
      payload=Map([("new_post_id", @driver.SqlValue::Text(p1_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("promoted")),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )

  // One ReplacePost event simultaneously promotes p2 (draft -> promoted) AND supersedes p1 (promoted -> superseded)
  let _ = controller.dispatch(
    "ReplacePost",
    @runtime.InteractionContext::new(
      payload=Map([
        ("old_post_id", @driver.SqlValue::Text(p1_id)),
        ("new_post_id", @driver.SqlValue::Text(p2_id)),
      ]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("superseded")),
  )
  assert_eq(
    controller
    .find_one(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("promoted")),
  )

  driver.close()
}

///|
async test "StateMachine declared before sibling derived Count builds topological edge and transitions" {
  let status_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("pending"),
        @core.StateNodeSpec::new("approved"),
      ],
      initial_state="pending",
      transfers=[
        @core.StateTransferSpec::new(
          current="pending",
          next="approved",
          trigger_record="Post",
          trigger_mutation=@core.MutationEventKind::Update,
          trigger_keys=["approval_count"],
          trigger_match=Some(
            @core.BoolExp::atom(
              "approval_count",
              @core.MatchOp::gte(Json::number(2.0)),
            ),
          ),
          target_id_path="id",
        ),
      ],
    ),
  )
  let approval_cnt = @core.ComputationSpec::Count(
    @core.CountSpec::new(
      record_name="Approval",
      property_name=Some("approvals"),
    ),
  )
  // Deliberately declare `status` BEFORE sibling `approval_count`
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", computation=Some(status_sm)),
    @core.Property::int("approval_count", computation=Some(approval_cnt)),
  ])
  let approval = @core.Entity::new("Approval", properties=[
    @core.Property::string("reviewer"),
  ])
  let rel = @core.Relation::new(
    name=Some("PostApprovals"),
    source="Approval",
    source_property="post",
    target="Post",
    target_property="approvals",
    cardinality=@core.Cardinality::ManyToOne,
  )

  let schema = @core.Schema::new(entities=[post, approval], relations=[rel])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let registry = @computations.builtin_computation_registry(schema)
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  let p = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Post", Map([("title", @driver.SqlValue::Text("RFC-1"))]))
  let p_id = p.id().unwrap()
  assert_eq(
    controller
    .find_one("Post", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p_id)))
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending")),
  )

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Approval",
      Map([
        ("reviewer", @driver.SqlValue::Text("alice")),
        ("post", @driver.SqlValue::Text(p_id)),
      ]),
    )
  assert_eq(
    controller
    .find_one("Post", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p_id)))
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("pending")),
  )

  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Approval",
      Map([
        ("reviewer", @driver.SqlValue::Text("bob")),
        ("post", @driver.SqlValue::Text(p_id)),
      ]),
    )
  let p_after = controller
    .find_one("Post", @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p_id)))
    .unwrap()
  assert_eq(p_after.get("approval_count"), Some(@driver.SqlValue::Int(2L)))
  assert_eq(p_after.get("status"), Some(@driver.SqlValue::Text("approved")))

  // Verify true sibling cycle (Post.status <-> Post.approval_count) is still caught as CyclicComputationDependency
  let cyclic_cnt = @core.ComputationSpec::Count(
    @core.CountSpec::new(
      record_name="Approval",
      property_name=Some("approvals"),
      match_exp=Some(
        @core.BoolExp::atom(
          "post.status",
          @core.MatchOp::eq(Json::string("approved")),
        ),
      ),
    ),
  )
  let cyclic_post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::string("status", computation=Some(status_sm)),
    @core.Property::int("approval_count", computation=Some(cyclic_cnt)),
  ])
  let cyclic_schema = @core.Schema::new(entities=[cyclic_post, approval], relations=[
    rel,
  ])
  let cyclic_driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let cyclic_reg = @computations.builtin_computation_registry(cyclic_schema)
  let cyclic_ctrl = @runtime.Controller::new(
    cyclic_schema,
    cyclic_driver,
    registry=cyclic_reg,
  )
  let mut saw_cycle = false
  try {
    let _ = cyclic_ctrl.build_source_map()
  } catch {
    @runtime.RuntimeError::CyclicComputationDependency(_) => saw_cycle = true
    _ => ()
  }
  assert_true(saw_cycle)
  cyclic_driver.close()
  driver.close()
}

///|
async test "Global Count with ManyToMany nested filter tracks join-table link mutations" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
  ])
  let tag = @core.Entity::new("Tag", properties=[
    @core.Property::string("name"),
    @core.Property::boolean("active"),
  ])
  let rel = @core.Relation::new(
    name=Some("PostTag"),
    source="Post",
    source_property="tags",
    target="Tag",
    target_property="posts",
    cardinality=@core.Cardinality::ManyToMany,
  )
  let active_tagged_posts = @core.RealDictionary::new(
    "active_tagged_post_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Post",
          match_exp=Some(
            @core.BoolExp::atom(
              "tags.active",
              @core.MatchOp::eq(Json::boolean(true)),
            ),
          ),
        ),
      ),
    ),
  )
  let schema = @core.Schema::new(entities=[post, tag], relations=[rel], dictionaries=[
    active_tagged_posts,
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let registry = @computations.builtin_computation_registry(schema)
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("Post", Map([("title", @driver.SqlValue::Text("P1"))]))
  let t1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Tag",
      Map([
        ("name", @driver.SqlValue::Text("moonbit")),
        ("active", @driver.SqlValue::Bool(true)),
      ]),
    )
  let p1_id = p1.id().unwrap()
  let t1_id = t1.id().unwrap()
  assert_eq(
    controller.get_global_value("active_tagged_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Linking active tag via PostTag must update Global Count 0 -> 1
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .create_relation("PostTag", p1_id, t1_id)
  assert_eq(
    controller.get_global_value("active_tagged_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Deactivating tag updates 1 -> 0; reactivating updates 0 -> 1
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("active", @driver.SqlValue::Bool(false))]),
    )
  assert_eq(
    controller.get_global_value("active_tagged_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Tag",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(t1_id)),
      Map([("active", @driver.SqlValue::Bool(true))]),
    )
  assert_eq(
    controller.get_global_value("active_tagged_post_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Unlinking PostTag updates 1 -> 0
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .delete_relation("PostTag", p1_id, t1_id)
  assert_eq(
    controller.get_global_value("active_tagged_post_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  driver.close()
}

///|
async test "Global Count with OneToMany inverse nested filter tracks child FK bind and rebind" {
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
  let authors_with_pub = @core.RealDictionary::new(
    "authors_with_published_posts",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="User",
          match_exp=Some(
            @core.BoolExp::atom(
              "posts.status",
              @core.MatchOp::eq(Json::string("published")),
            ),
          ),
        ),
      ),
    ),
  )
  let schema = @core.Schema::new(entities=[user, post], relations=[rel], dictionaries=[
    authors_with_pub,
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let tracer = @computations.ExecutionTraceBook::new()
  let registry = @computations.builtin_computation_registry(
    schema,
    tracer=Some(tracer),
  )
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  let u1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Alice"))]))
  let u2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact("User", Map([("name", @driver.SqlValue::Text("Bob"))]))
  let p1 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Post1")),
        ("status", @driver.SqlValue::Text("published")),
      ]),
    )
  let p2 = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Post",
      Map([
        ("title", @driver.SqlValue::Text("Post2")),
        ("status", @driver.SqlValue::Text("published")),
      ]),
    )
  let u1_id = u1.id().unwrap()
  let u2_id = u2.id().unwrap()
  let p1_id = p1.id().unwrap()
  let p2_id = p2.id().unwrap()
  assert_eq(
    controller.get_global_value("authors_with_published_posts"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Bind p1.author = u1 -> 1 author has a published post
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("author", @driver.SqlValue::Text(u1_id))]),
    )
  assert_eq(
    controller.get_global_value("authors_with_published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Bind p2.author = u1 -> still 1 distinct author; then rebind p2.author = u2 -> 2 authors!
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
      Map([("author", @driver.SqlValue::Text(u1_id))]),
    )
  assert_eq(
    controller.get_global_value("authors_with_published_posts"),
    Some(@driver.SqlValue::Int(1L)),
  )
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p2_id)),
      Map([("author", @driver.SqlValue::Text(u2_id))]),
    )
  assert_eq(
    controller.get_global_value("authors_with_published_posts"),
    Some(@driver.SqlValue::Int(2L)),
  )

  // Unrelated Post.title update still Skips cleanly
  let trace = tracer.get("global:authors_with_published_posts").unwrap()
  let skips_before = trace.skip_count()
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Post",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(p1_id)),
      Map([("title", @driver.SqlValue::Text("Renamed"))]),
    )
  assert_true(trace.skip_count() > skips_before)

  driver.close()
}

///|
async test "Self-referencing InlineFkHost Property Count and nested Global Count" {
  let status_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
      states=[
        @core.StateNodeSpec::new("inactive"),
        @core.StateNodeSpec::new("active"),
      ],
      initial_state="inactive",
      transfers=[
        @core.StateTransferSpec::new(
          current="inactive",
          next="active",
          trigger_record=@core.interaction_event_entity_name,
          target_id_path="payload.employee_id",
          trigger_match=Some(
            @core.BoolExp::atom(
              "interaction_name",
              @core.MatchOp::eq(Json::string("ActivateEmployee")),
            ),
          ),
        ),
      ],
    ),
  )
  // Deliberately declare active_manager_count BEFORE sibling status StateMachine (Probe C1)
  let emp = @core.Entity::new("Employee", properties=[
    @core.Property::string("name"),
    @core.Property::string("role"),
    @core.Property::int(
      "active_manager_count",
      computation=Some(
        @core.ComputationSpec::Count(
          @core.CountSpec::new(
            record_name="Employee",
            property_name=Some("manager"),
            match_exp=Some(
              @core.BoolExp::atom(
                "status",
                @core.MatchOp::eq(Json::string("active")),
              ),
            ),
          ),
        ),
      ),
    ),
    @core.Property::string("status", computation=Some(status_sm)),
  ])
  let mgr_rel = @core.Relation::new(
    name=Some("EmployeeManager"),
    source="Employee",
    source_property="manager",
    target="Employee",
    target_property="reports",
    cardinality=@core.Cardinality::ManyToOne,
  )
  // Probe C2: self-referencing nested filter Global Count
  let senior_managed = @core.RealDictionary::new(
    "senior_managed_count",
    @core.ScalarType::Int,
    computation=Some(
      @core.ComputationSpec::Count(
        @core.CountSpec::new(
          record_name="Employee",
          match_exp=Some(
            @core.BoolExp::atom(
              "manager.role",
              @core.MatchOp::eq(Json::string("senior")),
            ),
          ),
        ),
      ),
    ),
  )
  let activate_ix = @core.Interaction::new(
    name="ActivateEmployee",
    action=@core.Action::new(
      "activateEmployee",
      kind=@core.ActionKind::Custom("activateEmployee"),
    ),
  )

  let schema = @core.Schema::new(
    entities=[emp],
    relations=[mgr_rel],
    dictionaries=[senior_managed],
    interactions=[activate_ix],
  )
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let registry = @computations.builtin_computation_registry(schema)
  let controller = @runtime.Controller::new(schema, driver, registry~)
  controller.setup()

  let mgr = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Employee",
      Map([
        ("name", @driver.SqlValue::Text("Boss")),
        ("role", @driver.SqlValue::Text("senior")),
      ]),
    )
  let sub = controller
    .test_writer(@test_support.TestCap::mint())
    .create_fact(
      "Employee",
      Map([
        ("name", @driver.SqlValue::Text("Dev")),
        ("role", @driver.SqlValue::Text("junior")),
      ]),
    )
  let mgr_id = mgr.id().unwrap()
  let sub_id = sub.id().unwrap()

  assert_eq(
    controller.get_global_value("senior_managed_count"),
    Some(@driver.SqlValue::Int(0L)),
  )
  assert_eq(
    controller
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sub_id)),
    )
    .unwrap()
    .get("active_manager_count"),
    Some(@driver.SqlValue::Int(0L)),
  )

  // Probe C2: updating sub.manager = mgr_id must update senior_managed_count 0 -> 1
  let _ = controller
    .test_writer(@test_support.TestCap::mint())
    .update_fact(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sub_id)),
      Map([("manager", @driver.SqlValue::Text(mgr_id))]),
    )
  assert_eq(
    controller.get_global_value("senior_managed_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  // Probe C1: activating mgr via StateMachine must propagate to subordinate sub.active_manager_count 0 -> 1!
  let _ = controller.dispatch(
    "ActivateEmployee",
    @runtime.InteractionContext::new(
      payload=Map([("employee_id", @driver.SqlValue::Text(mgr_id))]),
    ),
  )
  assert_eq(
    controller
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(mgr_id)),
    )
    .unwrap()
    .get("status"),
    Some(@driver.SqlValue::Text("active")),
  )
  assert_eq(
    controller
    .find_one(
      "Employee",
      @storage.MatchExp::Eq("id", @driver.SqlValue::Text(sub_id)),
    )
    .unwrap()
    .get("active_manager_count"),
    Some(@driver.SqlValue::Int(1L)),
  )

  driver.close()
}
