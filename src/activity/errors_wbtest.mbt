///|
test "whitebox: ActivityStateError encode/decode round-trip for all variants" {
  let sample_errors : Array[ActivityStateError] = [
    ActivityStateError::MissingActivityId(activity="a", interaction="step"),
    ActivityStateError::ActivityNotFound(activity="a", activity_id="id1"),
    ActivityStateError::ActivityInstanceMismatch(
      expected_activity="a",
      actual_activity="b",
      activity_id="id1",
    ),
    ActivityStateError::DefinitionDrift(
      activity="a",
      activity_id="id1",
      detail="branch mismatch",
    ),
    ActivityStateError::CorruptedState(
      activity="a",
      activity_id="id1",
      detail="bad json",
    ),
    ActivityStateError::InteractionNotAvailable(
      activity="a",
      activity_id="id1",
      interaction="step",
    ),
    ActivityStateError::ConcurrentModification(
      activity="a",
      activity_id="id1",
      interaction="step",
    ),
    ActivityStateError::NoMatchingGatewayBranch(
      activity="a",
      activity_id="id1",
      gateway="gw1",
    ),
    ActivityStateError::AdmissionDenied(
      activity="a",
      interaction="step",
      reason="forbidden",
    ),
    ActivityStateError::UnknownActivity("ghost"),
  ]
  for sample in sample_errors {
    let encoded = encode_activity_state_error(sample)
    assert_eq(decode_activity_state_error(encoded), Some(sample))
  }
}
