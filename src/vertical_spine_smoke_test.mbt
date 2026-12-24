///|
async test "vertical spine smoke: core -> driver -> storage -> runtime -> computations commit and atomic rollback" {
  let status_sm = @core.ComputationSpec::StateMachine(
    @core.StateMachineSpec::new(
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
          target_id_path="payload.article_id",
        ),
      ],
    ),
  )
  let count_spec = @core.ComputationSpec::Count(
    @core.CountSpec::new(record_name="Article"),
  )
  let article = @core.Entity::new("Article", properties=[
    @core.Property::string("title"),
    @core.Property::string("author"),
    @core.Property::string("status", computation=Some(status_sm)),
    @core.Property::int("review_count", computation=Some(count_spec)),
  ])
  let create_article = @core.Interaction::new(
    name="CreateArticle",
    action=@core.Action::new("createArticle", kind=@core.ActionKind::Create),
    payload=Some(
      @core.Payload::new([
        @core.PayloadItem::new(
          "title",
          @core.PayloadItemType::Scalar(@core.ScalarType::String),
          required=true,
        ),
      ]),
    ),
    conditions=Some(
      @core.Conditions::and_(
        @core.Conditions::single(
          @core.Condition::new(
            "non_empty_title",
            predicate=Some(
              @core.BoolExp::atom("payload.title", @core.MatchOp::ne("")),
            ),
          ),
        ),
        @core.Conditions::single(
          @core.Condition::new(
            "actor_present",
            handler_name=Some("require_actor"),
          ),
        ),
      ),
    ),
  )
  let tamper_article = @core.Interaction::new(
    name="TamperArticle",
    action=@core.Action::new("tamperArticle", kind=@core.ActionKind::Create),
  )

  let schema = @core.Schema::new(entities=[article], interactions=[
    create_article, tamper_article,
  ])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let controller = @computations.new_controller(schema, driver, clock~)

  // Register representative built-in computation handles from src/computations
  let sm_handle = @computations.build_computation_handle(
    "article_status",
    @runtime.ComputationTarget::Property(entity="Article", property="status"),
    status_sm,
  )
  let cnt_handle = @computations.build_computation_handle(
    "article_review_count",
    @runtime.ComputationTarget::Property(
      entity="Article",
      property="review_count",
    ),
    count_spec,
  )
  controller.register_computation(@kernel.Cap::mint(), sm_handle)
  controller.register_computation(@kernel.Cap::mint(), cnt_handle)
  assert_eq(controller.computation_count(), 2)

  controller.register_condition("require_actor", async fn(ctx) {
    let _ = ctx.find_records("Article")
    ctx.interaction_ctx.user_id is Some(_)
  })
  controller.register_action("CreateArticle", async fn(write_ctx, ictx) {
    let title = match ictx.payload.get("title") {
      Some(v) => v
      None => @driver.SqlValue::Text("")
    }
    let author = match ictx.user_id {
      Some(u) => @driver.SqlValue::Text(u)
      None => @driver.SqlValue::Text("anonymous")
    }
    let rec : Map[String, @driver.SqlValue] = Map([])
    rec.set("title", title)
    rec.set("author", author)
    let _ = write_ctx.create_fact("Article", rec)
    if title == @driver.SqlValue::Text("ROLLBACK_ME") {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="CreateArticle",
        message="abort after fact write",
      )
    }
  })
  controller.register_action("TamperArticle", async fn(write_ctx, _ictx) {
    let rec : Map[String, @driver.SqlValue] = Map([])
    rec.set("title", @driver.SqlValue::Text("Illegal"))
    rec.set("author", @driver.SqlValue::Text("mallory"))
    rec.set("review_count", @driver.SqlValue::Int(42L))
    let _ = write_ctx.create_fact("Article", rec)
  })

  controller.setup()

  // 1. Happy path: single-entity write + event persisted in one transaction
  let ok_payload : Map[String, @driver.SqlValue] = Map([])
  ok_payload.set("title", @driver.SqlValue::Text("Axiom Vertical Spine"))
  let res = controller.dispatch(
    "CreateArticle",
    @runtime.InteractionContext::new(user_id=Some("alice"), payload=ok_payload),
  )
  assert_eq(res.interaction_name, "CreateArticle")
  let articles = controller.find_records(
    "Article",
    match_exp=@storage.MatchExp::Eq("author", @driver.SqlValue::Text("alice")),
  )
  assert_eq(articles.length(), 1)
  assert_eq(
    articles[0].get("title"),
    Some(@driver.SqlValue::Text("Axiom Vertical Spine")),
  )
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 2. Admission denial via BoolExp predicate: rolls back cleanly
  let empty_payload : Map[String, @driver.SqlValue] = Map([])
  empty_payload.set("title", @driver.SqlValue::Text(""))
  let mut saw_denied = false
  try {
    let _ = controller.dispatch(
      "CreateArticle",
      @runtime.InteractionContext::new(
        user_id=Some("alice"),
        payload=empty_payload,
      ),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition~, ..) =>
      saw_denied = condition == "non_empty_title"
    _ => ()
  }
  assert_true(saw_denied)
  assert_eq(controller.find_records("Article").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 3. Mid-action failure: both Article insert AND _InteractionEvent_ rolled back
  let fail_payload : Map[String, @driver.SqlValue] = Map([])
  fail_payload.set("title", @driver.SqlValue::Text("ROLLBACK_ME"))
  let mut saw_rollback = false
  try {
    let _ = controller.dispatch(
      "CreateArticle",
      @runtime.InteractionContext::new(
        user_id=Some("alice"),
        payload=fail_payload,
      ),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => saw_rollback = true
    _ => ()
  }
  assert_true(saw_rollback)
  assert_eq(controller.find_records("Article").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 4. Interaction action attempting to tamper derived field fails and rolls back event
  let mut saw_tamper = false
  try {
    let _ = controller.dispatch(
      "TamperArticle",
      @runtime.InteractionContext::new(user_id=Some("mallory")),
    )
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      saw_tamper = entity == "Article" && field == "review_count"
    _ => ()
  }
  assert_true(saw_tamper)
  assert_eq(controller.find_records("Article").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )
  driver.close()
}
