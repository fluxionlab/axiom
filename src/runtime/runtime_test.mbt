///|
async test "Controller dispatch commits atomically and rolls back on admission denial or action failure" {
  let post = @core.Entity::new("Post", properties=[
    @core.Property::string("title"),
    @core.Property::int(
      "comment_count",
      computation=Some(
        @core.ComputationSpec::Count(@core.CountSpec::new(record_name="Post")),
      ),
    ),
  ])
  let create_post = @core.Interaction::new(
    name="CreatePost",
    action=@core.Action::new("createPost", kind=@core.ActionKind::Create),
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
      @core.Conditions::single(
        @core.Condition::new("must_be_allowed", handler_name=Some("allow_user")),
      ),
    ),
  )
  let schema = @core.Schema::new(entities=[post], interactions=[create_post])
  let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open_memory()
  let clock = @runtime.ManualClock::new(initial_ms=1700000000000L)
  let controller = @runtime.Controller::new(schema, driver, clock~)

  controller.register_condition("allow_user", async fn(ctx) {
    let _ = ctx.find_records("Post")
    match ctx.interaction_ctx.user_id {
      Some("banned") => false
      Some(_) => true
      None => false
    }
  })

  controller.register_action("CreatePost", async fn(write_ctx, ictx) {
    let title = match ictx.payload.get("title") {
      Some(v) => v
      None => @driver.SqlValue::Text("")
    }
    let data : Map[String, @driver.SqlValue] = Map([])
    data.set("title", title)
    let _ = write_ctx.create_fact("Post", data)
    if title == @driver.SqlValue::Text("FAIL_AFTER_INSERT") {
      raise @runtime.RuntimeError::ActionFailed(
        interaction="CreatePost",
        message="simulated mid-action failure",
      )
    }
  })

  controller.setup()

  // 1. Valid dispatch commits Post + _InteractionEvent_
  let p1 : Map[String, @driver.SqlValue] = Map([])
  p1.set("title", @driver.SqlValue::Text("First Post"))
  let res = controller.dispatch(
    "CreatePost",
    @runtime.InteractionContext::new(user_id=Some("alice"), payload=p1),
  )
  assert_eq(res.interaction_name, "CreatePost")
  assert_eq(res.mutations.length(), 2)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 2. Admission denial rejects and leaves DB unchanged
  clock.advance(1000L)
  let p2 : Map[String, @driver.SqlValue] = Map([])
  p2.set("title", @driver.SqlValue::Text("Blocked Post"))
  let mut saw_denied = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(user_id=Some("banned"), payload=p2),
    )
  } catch {
    @runtime.RuntimeError::AdmissionDenied(condition~, ..) =>
      saw_denied = condition == "must_be_allowed"
    _ => ()
  }
  assert_true(saw_denied)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 3. Mid-action failure rolls back BOTH the inserted Post AND _InteractionEvent_
  let p3 : Map[String, @driver.SqlValue] = Map([])
  p3.set("title", @driver.SqlValue::Text("FAIL_AFTER_INSERT"))
  let mut saw_action_err = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(user_id=Some("alice"), payload=p3),
    )
  } catch {
    @runtime.RuntimeError::ActionFailed(..) => saw_action_err = true
    _ => ()
  }
  assert_true(saw_action_err)
  assert_eq(controller.find_records("Post").length(), 1)
  assert_eq(
    controller.find_records(@core.interaction_event_entity_name).length(),
    1,
  )

  // 4. Direct fact write to derived property is rejected
  let bad_fact : Map[String, @driver.SqlValue] = Map([])
  bad_fact.set("title", @driver.SqlValue::Text("Tampered"))
  bad_fact.set("comment_count", @driver.SqlValue::Int(999L))
  let mut saw_forbidden = false
  try {
    let _ = controller.create_fact("Post", bad_fact)
  } catch {
    @runtime.RuntimeError::DerivedFieldWriteForbidden(entity~, field~) =>
      saw_forbidden = entity == "Post" && field == "comment_count"
    _ => ()
  }
  assert_true(saw_forbidden)
  assert_eq(controller.find_records("Post").length(), 1)

  // 5. Missing required payload item and unknown interaction are cleanly rejected
  let mut saw_invalid_payload = false
  try {
    let _ = controller.dispatch(
      "CreatePost",
      @runtime.InteractionContext::new(user_id=Some("alice")),
    )
  } catch {
    @runtime.RuntimeError::InvalidPayload(..) => saw_invalid_payload = true
    _ => ()
  }
  assert_true(saw_invalid_payload)

  let mut saw_unknown_interaction = false
  try {
    let _ = controller.dispatch(
      "DoesNotExist",
      @runtime.InteractionContext::new(user_id=Some("alice")),
    )
  } catch {
    @runtime.RuntimeError::UnknownInteraction(name) =>
      saw_unknown_interaction = name == "DoesNotExist"
    _ => ()
  }
  assert_true(saw_unknown_interaction)
  driver.close()
}
