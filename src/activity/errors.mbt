///|
/// Compile-time and definition-time errors for declarative `Activity` workflows.
#derive(Eq, Debug)
pub(all) suberror ActivityError {
  InvalidIdentifier(kind~ : String, name~ : String, detail~ : String)
  DuplicateActivityName(String)
  DuplicateNodeName(activity~ : String, node~ : String)
  DuplicateInteractionName(activity~ : String, interaction~ : String)
  EmptyActivity(activity~ : String)
  EmptyGroup(activity~ : String, group~ : String)
  UnknownTransferEndpoint(
    activity~ : String,
    transfer~ : String,
    role~ : String,
    endpoint~ : String,
  )
  CrossLevelTransfer(
    activity~ : String,
    transfer~ : String,
    role~ : String,
    endpoint~ : String,
  )
  MultipleOutgoingTransfers(activity~ : String, source~ : String)
  CyclicGraph(activity~ : String, cycle~ : Array[String])
  InvalidStartNodeCount(activity~ : String, count~ : Int32)
  InvalidEndNodeCount(activity~ : String, count~ : Int32)
  InvalidGateway(activity~ : String, gateway~ : String, detail~ : String)
  UnreachableNode(activity~ : String, node~ : String)
}

///|
/// Runtime workflow state, admission, drift, gateway routing, and CAS errors.
#derive(Eq, Debug)
pub(all) suberror ActivityStateError {
  MissingActivityId(activity~ : String, interaction~ : String)
  ActivityNotFound(activity~ : String, activity_id~ : String)
  ActivityInstanceMismatch(
    expected_activity~ : String,
    actual_activity~ : String,
    activity_id~ : String,
  )
  DefinitionDrift(activity~ : String, activity_id~ : String, detail~ : String)
  CorruptedState(activity~ : String, activity_id~ : String, detail~ : String)
  InteractionNotAvailable(
    activity~ : String,
    activity_id~ : String,
    interaction~ : String,
  )
  ConcurrentModification(
    activity~ : String,
    activity_id~ : String,
    interaction~ : String,
  )
  NoMatchingGatewayBranch(
    activity~ : String,
    activity_id~ : String,
    gateway~ : String,
  )
  AdmissionDenied(activity~ : String, interaction~ : String, reason~ : String)
  UnknownActivity(String)
}

///|
let activity_error_prefix : String = "[AXIOM_ACTIVITY:"

///|
fn activity_state_error_tag(err : ActivityStateError) -> String {
  match err {
    MissingActivityId(..) => "MissingActivityId"
    ActivityNotFound(..) => "ActivityNotFound"
    ActivityInstanceMismatch(..) => "ActivityInstanceMismatch"
    DefinitionDrift(..) => "DefinitionDrift"
    CorruptedState(..) => "CorruptedState"
    InteractionNotAvailable(..) => "InteractionNotAvailable"
    ConcurrentModification(..) => "ConcurrentModification"
    NoMatchingGatewayBranch(..) => "NoMatchingGatewayBranch"
    AdmissionDenied(..) => "AdmissionDenied"
    UnknownActivity(_) => "UnknownActivity"
  }
}

///|
/// Encodes an `ActivityStateError` into a deterministic machine-readable string
/// prefixed with `[AXIOM_ACTIVITY:<Variant>]` so it survives `Controller::dispatch`
/// error lifting without modifying `RuntimeError`.
pub fn encode_activity_state_error(err : ActivityStateError) -> String {
  let obj : Map[String, Json] = Map([])
  match err {
    MissingActivityId(activity~, interaction~) => {
      obj.set("activity", Json::string(activity))
      obj.set("interaction", Json::string(interaction))
    }
    ActivityNotFound(activity~, activity_id~) => {
      obj.set("activity", Json::string(activity))
      obj.set("activity_id", Json::string(activity_id))
    }
    ActivityInstanceMismatch(expected_activity~, actual_activity~, activity_id~) => {
      obj.set("expected_activity", Json::string(expected_activity))
      obj.set("actual_activity", Json::string(actual_activity))
      obj.set("activity_id", Json::string(activity_id))
    }
    DefinitionDrift(activity~, activity_id~, detail~) => {
      obj.set("activity", Json::string(activity))
      obj.set("activity_id", Json::string(activity_id))
      obj.set("detail", Json::string(detail))
    }
    CorruptedState(activity~, activity_id~, detail~) => {
      obj.set("activity", Json::string(activity))
      obj.set("activity_id", Json::string(activity_id))
      obj.set("detail", Json::string(detail))
    }
    InteractionNotAvailable(activity~, activity_id~, interaction~) => {
      obj.set("activity", Json::string(activity))
      obj.set("activity_id", Json::string(activity_id))
      obj.set("interaction", Json::string(interaction))
    }
    ConcurrentModification(activity~, activity_id~, interaction~) => {
      obj.set("activity", Json::string(activity))
      obj.set("activity_id", Json::string(activity_id))
      obj.set("interaction", Json::string(interaction))
    }
    NoMatchingGatewayBranch(activity~, activity_id~, gateway~) => {
      obj.set("activity", Json::string(activity))
      obj.set("activity_id", Json::string(activity_id))
      obj.set("gateway", Json::string(gateway))
    }
    AdmissionDenied(activity~, interaction~, reason~) => {
      obj.set("activity", Json::string(activity))
      obj.set("interaction", Json::string(interaction))
      obj.set("reason", Json::string(reason))
    }
    UnknownActivity(name) => obj.set("name", Json::string(name))
  }
  activity_error_prefix +
  activity_state_error_tag(err) +
  "]" +
  Json::object(obj).stringify()
}

///|
fn json_get_string(obj : Map[String, Json], key : String) -> String? {
  match obj.get(key) {
    Some(String(s)) => Some(s)
    _ => None
  }
}

///|
/// Decodes an encoded `[AXIOM_ACTIVITY:<Variant>]{...}` payload embedded in a
/// runtime error message back into a typed `ActivityStateError`.
pub fn decode_activity_state_error(message : String) -> ActivityStateError? {
  let start = match message.find(activity_error_prefix) {
    Some(i) => i
    None => return None
  }
  let after_prefix = message[start + activity_error_prefix.length():].to_owned()
  let close_idx = match after_prefix.find("]") {
    Some(i) => i
    None => return None
  }
  let tag = after_prefix[:close_idx].to_owned()
  let json_part = after_prefix[close_idx + 1:].to_owned()
  let parsed = @json.parse(json_part) catch { _ => return None }
  let obj = match parsed {
    Object(m) => m
    _ => return None
  }
  match tag {
    "MissingActivityId" =>
      match
        (json_get_string(obj, "activity"), json_get_string(obj, "interaction")) {
        (Some(activity), Some(interaction)) =>
          Some(ActivityStateError::MissingActivityId(activity~, interaction~))
        _ => None
      }
    "ActivityNotFound" =>
      match
        (json_get_string(obj, "activity"), json_get_string(obj, "activity_id")) {
        (Some(activity), Some(activity_id)) =>
          Some(ActivityStateError::ActivityNotFound(activity~, activity_id~))
        _ => None
      }
    "ActivityInstanceMismatch" =>
      match
        (
          json_get_string(obj, "expected_activity"),
          json_get_string(obj, "actual_activity"),
          json_get_string(obj, "activity_id"),
        ) {
        (Some(expected_activity), Some(actual_activity), Some(activity_id)) =>
          Some(
            ActivityStateError::ActivityInstanceMismatch(
              expected_activity~,
              actual_activity~,
              activity_id~,
            ),
          )
        _ => None
      }
    "DefinitionDrift" =>
      match
        (
          json_get_string(obj, "activity"),
          json_get_string(obj, "activity_id"),
          json_get_string(obj, "detail"),
        ) {
        (Some(activity), Some(activity_id), Some(detail)) =>
          Some(
            ActivityStateError::DefinitionDrift(
              activity~,
              activity_id~,
              detail~,
            ),
          )
        _ => None
      }
    "CorruptedState" =>
      match
        (
          json_get_string(obj, "activity"),
          json_get_string(obj, "activity_id"),
          json_get_string(obj, "detail"),
        ) {
        (Some(activity), Some(activity_id), Some(detail)) =>
          Some(
            ActivityStateError::CorruptedState(activity~, activity_id~, detail~),
          )
        _ => None
      }
    "InteractionNotAvailable" =>
      match
        (
          json_get_string(obj, "activity"),
          json_get_string(obj, "activity_id"),
          json_get_string(obj, "interaction"),
        ) {
        (Some(activity), Some(activity_id), Some(interaction)) =>
          Some(
            ActivityStateError::InteractionNotAvailable(
              activity~,
              activity_id~,
              interaction~,
            ),
          )
        _ => None
      }
    "ConcurrentModification" =>
      match
        (
          json_get_string(obj, "activity"),
          json_get_string(obj, "activity_id"),
          json_get_string(obj, "interaction"),
        ) {
        (Some(activity), Some(activity_id), Some(interaction)) =>
          Some(
            ActivityStateError::ConcurrentModification(
              activity~,
              activity_id~,
              interaction~,
            ),
          )
        _ => None
      }
    "NoMatchingGatewayBranch" =>
      match
        (
          json_get_string(obj, "activity"),
          json_get_string(obj, "activity_id"),
          json_get_string(obj, "gateway"),
        ) {
        (Some(activity), Some(activity_id), Some(gateway)) =>
          Some(
            ActivityStateError::NoMatchingGatewayBranch(
              activity~,
              activity_id~,
              gateway~,
            ),
          )
        _ => None
      }
    "AdmissionDenied" =>
      match
        (
          json_get_string(obj, "activity"),
          json_get_string(obj, "interaction"),
          json_get_string(obj, "reason"),
        ) {
        (Some(activity), Some(interaction), Some(reason)) =>
          Some(
            ActivityStateError::AdmissionDenied(
              activity~,
              interaction~,
              reason~,
            ),
          )
        _ => None
      }
    "UnknownActivity" =>
      match json_get_string(obj, "name") {
        Some(name) => Some(ActivityStateError::UnknownActivity(name))
        None => None
      }
    _ => None
  }
}

///|
fn split_scoped_name(scoped : String) -> (String, String)? {
  match scoped.find(":") {
    Some(idx) => {
      let left = scoped[:idx].to_owned()
      let right = scoped[idx + 1:].to_owned()
      if left.is_empty() || right.is_empty() {
        None
      } else {
        Some((left, right))
      }
    }
    None => None
  }
}

///|
/// Classifies a `@runtime.RuntimeError` produced by `Controller::dispatch` or
/// `ActivityManager::dispatch` into a structured `ActivityStateError` when applicable.
pub fn classify_runtime_error(
  err : @runtime.RuntimeError,
) -> ActivityStateError? {
  match err {
    @runtime.RuntimeError::AdmissionDenied(interaction~, condition~, reason~) =>
      match decode_activity_state_error(reason) {
        Some(decoded) => Some(decoded)
        None =>
          match split_scoped_name(interaction) {
            Some((activity, inter)) =>
              Some(
                ActivityStateError::AdmissionDenied(
                  activity~,
                  interaction=inter,
                  reason=condition + ": " + reason,
                ),
              )
            None => None
          }
      }
    @runtime.RuntimeError::ActionFailed(message~, ..) =>
      decode_activity_state_error(message)
    @runtime.RuntimeError::UnknownInteraction(name) =>
      match split_scoped_name(name) {
        Some((activity, _)) =>
          Some(ActivityStateError::UnknownActivity(activity))
        None => None
      }
    _ => None
  }
}
