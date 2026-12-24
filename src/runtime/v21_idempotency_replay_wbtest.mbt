///|
test "idempotency result codec lossless round-trip for all SqlValue types, hydrated relations, nested nodes, and legacy rows" {
  let min_i64 : Int64 = -9223372036854775807L - 1L
  let max_i64 : Int64 = 9223372036854775807L
  let big_dec = @core.DecimalValue::from_string(
    "999999999999999999999999.12345678",
  )
  let zero_scale4 = @core.DecimalValue::from_string("0.0000")
  let neg_scale2 = @core.DecimalValue::from_string("-75.50")
  let bin = Bytes::from_array([b'\x00', b'\x0f', b'\x80', b'\xff'])
  let empty_bin = Bytes::from_array([])

  let grandchild = @storage.HydratedNode::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("gc-1")),
      ("limit", @driver.SqlValue::Decimal(neg_scale2)),
    ]),
  )
  let child_rr = @storage.RelatedRecord::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("child-1")),
      ("seq", @driver.SqlValue::Int(max_i64)),
      ("active", @driver.SqlValue::Bool(true)),
    ]),
    nested_nodes=[grandchild],
    nested_links=Map([
      ("parent_org", @storage.HydratedNodeLinks::One(Some(0))),
      ("empty_one", @storage.HydratedNodeLinks::One(None)),
      ("tags", @storage.HydratedNodeLinks::Many([0])),
    ]),
  )
  let many_rr = @storage.RelatedRecord::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("item-1")),
      ("raw", @driver.SqlValue::Bytes(bin)),
    ]),
  )

  let rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("rec-1")),
      ("null_col", @driver.SqlValue::Null),
      ("bool_true", @driver.SqlValue::Bool(true)),
      ("bool_false", @driver.SqlValue::Bool(false)),
      ("i64_min", @driver.SqlValue::Int(min_i64)),
      ("i64_max", @driver.SqlValue::Int(max_i64)),
      ("i64_zero", @driver.SqlValue::Int(0L)),
      ("float_val", @driver.SqlValue::Float(-12.75)),
      ("dec_big", @driver.SqlValue::Decimal(big_dec)),
      ("dec_zero", @driver.SqlValue::Decimal(zero_scale4)),
      ("text_val", @driver.SqlValue::Text("plain text")),
      ("bytes_val", @driver.SqlValue::Bytes(bin)),
      ("bytes_empty", @driver.SqlValue::Bytes(empty_bin)),
    ]),
    relations=Map([
      ("owner", @storage.HydratedRelation::One(Some(child_rr))),
      ("optional_rel", @storage.HydratedRelation::One(None)),
      ("items", @storage.HydratedRelation::Many([many_rr])),
    ]),
  )
  let old_rec = @storage.Record::new(
    fields=Map([
      ("id", @driver.SqlValue::Text("rec-1")),
      ("dec_zero", @driver.SqlValue::Decimal(neg_scale2)),
    ]),
  )

  let events : Array[@storage.RecordMutationEvent] = [
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Create,
      record_name="Ledger",
      record_id="rec-1",
      record=Some(rec),
      old_record=None,
      changed_keys=["id", "dec_big"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Update,
      record_name="Ledger",
      record_id="rec-1",
      record=Some(rec),
      old_record=Some(old_rec),
      changed_keys=["dec_zero"],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Delete,
      record_name="Ledger",
      record_id="rec-1",
      record=None,
      old_record=Some(old_rec),
      changed_keys=[],
    ),
    @storage.RecordMutationEvent::new(
      kind=@core.MutationEventKind::Any,
      record_name="Ledger",
      record_id="rec-2",
      record=None,
      old_record=None,
      changed_keys=[],
    ),
  ]

  let encoded = encode_idempotency_result_json(
    "ev-100",
    "op_ledger",
    events,
    Map([]),
    @secret_values.SecretValues::new(),
  )
  let decoded = decode_idempotency_result(Some(encoded))
  let decoded_events = decoded.mutations
  assert_eq(decoded.event_id, "ev-100")
  assert_eq(decoded_events, events)

  // Verify exact Decimal scale preservation (0.0000 has scale == 4, not 0)
  let decoded_zero = decoded_events[0].record
    .unwrap()
    .get("dec_zero")
    .unwrap()
    .as_decimal()
    .unwrap()
  assert_eq(decoded_zero.scale, 4)
  assert_eq(decoded_zero.to_string(), "0.0000")

  // Verify doubly-nested JSON secret scrubbing inside SqlValue::Text
  let nested_secret_ev = @storage.RecordMutationEvent::new(
    kind=@core.MutationEventKind::Create,
    record_name="_InteractionEvent_",
    record_id="ev-200",
    record=Some(
      @storage.Record::new(
        fields=Map([
          (
            "payload_json",
            @driver.SqlValue::Text(
              "{\"meta\":\"{\\\"api_secret\\\":\\\"sk-deep-secret\\\",\\\"ok\\\":1}\",\"note\":\"token=sk-plain-tok\"}",
            ),
          ),
        ]),
      ),
    ),
  )
  let scrubbed_json = encode_idempotency_result_json(
    "ev-200",
    "op_secret",
    [nested_secret_ev],
    Map([("api_secret", true)]),
    @secret_values.SecretValues::listed(["sk-plain-tok"]),
  )
  assert_false(scrubbed_json.contains("sk-deep-secret"))
  assert_false(scrubbed_json.contains("api_secret"))
  assert_false(scrubbed_json.contains("sk-plain-tok"))
  assert_true(scrubbed_json.contains("ok"))

  // Verify legacy result_json without "mutations", None, and malformed JSON
  let short = decode_idempotency_result(
    Some("{\"event_id\":\"ev-legacy\",\"interaction_name\":\"old_op\"}"),
  )
  assert_eq(short.event_id, "ev-legacy")
  assert_eq(short.mutations.length(), 0)
  let none = decode_idempotency_result(None)
  assert_eq(none.event_id, "")
  assert_eq(none.mutations.length(), 0)
  let bad = decode_idempotency_result(Some("not-json"))
  assert_eq(bad.event_id, "")
  assert_eq(bad.mutations.length(), 0)
}
