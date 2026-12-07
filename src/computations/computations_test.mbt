///|
async test "CountHandle executes incremental delta without full table scan and StateMachineHandle registers cleanly" {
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

  let next_val = @driver.with_transaction(driver, async fn(tx) {
    let ctx : @runtime.ComputationContext = { storage, tx, now_ms: 100L, }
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
  controller.register_computation(count_handle)
  controller.register_computation(sm_handle)
  assert_eq(controller.computation_count(), 2)

  // Unimplemented Q-04 operator returns typed Unsupported error
  let mut saw_unsupported = false
  try {
    let _ = @computations.build_computation_handle(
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
  } catch {
    @runtime.RuntimeError::Unsupported(_) => saw_unsupported = true
    _ => ()
  }
  assert_true(saw_unsupported)
  driver.close()
}
