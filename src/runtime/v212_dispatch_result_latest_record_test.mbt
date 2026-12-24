///|
/// Unit and controller tests for `DispatchResult::latest_record` and
/// `DispatchResult::final_records` verifying causal folding, delete fallback,
/// first-appearance ordering, clone isolation, and immutability of `mutations`.

///|
fn mk_v212_dispatch_result(
  mutations : Array[@storage.RecordMutationEvent],
) -> @runtime.DispatchResult {
  {
    event_id: "ev_test_1",
    interaction_name: "TestDispatch",
    mutations,
    data: [],
    read_only: false,
    entity_retention: None,
    outcome: None,
    attempts: 1,
    isolation: @driver.IsolationLevel::ReadCommitted,
    post_commit_phase: @runtime.PostCommitPhase::complete(),
    side_effect_results: [],
    after_dispatch_context: Map([]),
    scheduled_trigger_deferred_to_ms: None,
    error: None,
  }
}

///|
fn mk_v212_rec(id : String, status : String, seq : Int64) -> @storage.Record {
  @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text(id)),
      ("status", @driver.SqlValue::Text(status)),
      ("seq_no", @driver.SqlValue::Int(seq)),
    ]),
  )
}

///|
test "DispatchResult::latest_record and final_records handle empty and cross-table mutations" {
  let empty = mk_v212_dispatch_result([])
  assert_eq(empty.latest_record("Order"), None)
  assert_eq(empty.latest_record("Order", record_id="o1"), None)
  assert_eq(empty.final_records("Order"), [])

  let other_rec = mk_v212_rec("ev_1", "logged", 1L)
  let order_rec = mk_v212_rec("o1", "draft", 10L)
  let res = mk_v212_dispatch_result([
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="_InteractionEvent_",
      record_id="ev_1",
      record=Some(other_rec),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(order_rec),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="AuditLog",
      record_id="a1",
      record=Some(mk_v212_rec("a1", "created", 2L)),
    ),
  ])

  assert_eq(res.latest_record("Missing"), None)
  assert_eq(res.final_records("Missing"), [])
  assert_eq(res.latest_record("Order"), Some(order_rec))
  assert_eq(res.latest_record("Order", record_id="o1"), Some(order_rec))
  assert_eq(res.latest_record("Order", record_id="o2"), None)
  assert_eq(res.final_records("Order"), [order_rec])
}

///|
test "DispatchResult::latest_record and final_records fold Create, Update, Delete, and fallback" {
  let o1_v1 = mk_v212_rec("o1", "draft", 0L)
  let o1_v2 = mk_v212_rec("o1", "draft", 101L)
  let o1_v3 = mk_v212_rec("o1", "active", 101L)
  let o2_v1 = mk_v212_rec("o2", "draft", 102L)
  let o3_v1 = mk_v212_rec("o3", "draft", 103L)
  let o3_v2 = mk_v212_rec("o3", "queued", 103L)

  // Scenario 1: Create o1 -> Update o1 -> Create o2 -> Update o1 -> Delete o2
  // Last written row `o2` is deleted, so omitted `record_id` must fall back to surviving `o1_v3`.
  let res1 = mk_v212_dispatch_result([
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v2),
      old_record=Some(o1_v1),
      changed_keys=["seq_no"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o2",
      record=Some(o2_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v3),
      old_record=Some(o1_v2),
      changed_keys=["status"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="Order",
      record_id="o2",
      old_record=Some(o2_v1),
    ),
  ])
  assert_eq(res1.latest_record("Order"), Some(o1_v3))
  assert_eq(res1.latest_record("Order", record_id="o1"), Some(o1_v3))
  assert_eq(res1.latest_record("Order", record_id="o2"), None)
  assert_eq(res1.final_records("Order"), [o1_v3])

  // Scenario 2: Create o1 -> Create o2 -> Create o3 -> Update o1 -> Delete o2 -> Update o3
  // `final_records` preserves first-appearance order [o1_v3, o3_v2]; `latest_record` returns o3_v2.
  let res2 = mk_v212_dispatch_result([
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o2",
      record=Some(o2_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o3",
      record=Some(o3_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v3),
      old_record=Some(o1_v1),
      changed_keys=["status", "seq_no"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="Order",
      record_id="o2",
      old_record=Some(o2_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Order",
      record_id="o3",
      record=Some(o3_v2),
      old_record=Some(o3_v1),
      changed_keys=["status"],
    ),
  ])
  assert_eq(res2.final_records("Order"), [o1_v3, o3_v2])
  assert_eq(res2.latest_record("Order"), Some(o3_v2))

  // Scenario 3: Create o1 -> Create o2 -> Update o1
  // `latest_record` returns most recently written `o1_v3`, while `final_records` keeps [o1_v3, o2_v1].
  let res3 = mk_v212_dispatch_result([
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o2",
      record=Some(o2_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v3),
      old_record=Some(o1_v1),
      changed_keys=["status", "seq_no"],
    ),
  ])
  assert_eq(res3.latest_record("Order"), Some(o1_v3))
  assert_eq(res3.final_records("Order"), [o1_v3, o2_v1])

  // Scenario 4: All rows deleted -> None / []
  let res4 = mk_v212_dispatch_result([
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o2",
      record=Some(o2_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="Order",
      record_id="o1",
      old_record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="Order",
      record_id="o2",
      old_record=Some(o2_v1),
    ),
  ])
  assert_eq(res4.latest_record("Order"), None)
  assert_eq(res4.latest_record("Order", record_id="o1"), None)
  assert_eq(res4.final_records("Order"), [])

  // Scenario 5: Delete then recreate same primary key
  let o1_reborn = mk_v212_rec("o1", "recreated", 200L)
  let res5 = mk_v212_dispatch_result([
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="Order",
      record_id="o1",
      old_record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(o1_reborn),
    ),
  ])
  assert_eq(res5.latest_record("Order"), Some(o1_reborn))
  assert_eq(res5.latest_record("Order", record_id="o1"), Some(o1_reborn))
  assert_eq(res5.final_records("Order"), [o1_reborn])

  // Optional labelled argument forwarding (`record_id?=...`)
  let opt_some : String? = Some("o1")
  let opt_none : String? = None
  assert_eq(res3.latest_record("Order", record_id?=opt_some), Some(o1_v3))
  assert_eq(res3.latest_record("Order", record_id?=opt_none), Some(o1_v3))
}

///|
test "DispatchResult::latest_record and final_records return isolated clones and preserve mutations" {
  let o1_v1 = mk_v212_rec("o1", "draft", 1L)
  let o1_v2 = mk_v212_rec("o1", "active", 2L)
  let raw_events : Array[@storage.RecordMutationEvent] = [
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v1),
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Order",
      record_id="o1",
      record=Some(o1_v2),
      old_record=Some(o1_v1),
      changed_keys=["status", "seq_no"],
    ),
  ]
  let res = mk_v212_dispatch_result(raw_events)

  let got_latest = res.latest_record("Order", record_id="o1").unwrap()
  got_latest.fields.set("status", @driver.SqlValue::Text("tampered_latest"))

  let got_finals = res.final_records("Order")
  assert_eq(got_finals.length(), 1)
  got_finals[0].fields.set("status", @driver.SqlValue::Text("tampered_final"))

  // `res.mutations` causal sequence and snapshots must remain strictly untouched.
  assert_eq(res.mutations.length(), 2)
  assert_eq(res.mutations[0].kind, @core.MutationEventKind::Create)
  assert_eq(
    res.mutations[0].record.unwrap().get("status"),
    Some(@driver.SqlValue::Text("draft")),
  )
  assert_eq(res.mutations[1].kind, @core.MutationEventKind::Update)
  assert_eq(
    res.mutations[1].record.unwrap().get("status"),
    Some(@driver.SqlValue::Text("active")),
  )
  assert_eq(
    res.latest_record("Order").unwrap().get("status"),
    Some(@driver.SqlValue::Text("active")),
  )
  assert_eq(
    res.final_records("Order")[0].get("status"),
    Some(@driver.SqlValue::Text("active")),
  )
}
