///|
/// How a row is told to the application: a new one, without the columns that are secret.
fn Controller::told_row(
  self : Controller,
) -> (String, @storage.Record) -> @storage.Record {
  let plan = self.schema.plan()
  let table_map = self.storage.table_map(@kernel.Cap::mint())
  (record_name, row) => {
    redact_single_record_secrets(plan, table_map, record_name, row)
  }
}

///|
/// The events of a transaction for one receiver of the application: a hook, a handler, or the
/// caller. Each is given its own, so that what it does to them reaches nobody else.
fn Controller::told_events(
  self : Controller,
  events : @kept_events.KeptEvents,
) -> Array[@storage.RecordMutationEvent] {
  events.for_application(self.told_row())
}

///|
/// Tells every hook that the transaction of `operation_id` has committed. The only place that
/// does.
///
/// What was written stays written whatever a hook makes of it, so an error of one is not an error
/// of the operation: the next hook is told all the same, and the errors are given back.
async fn Controller::tell_committed(
  self : Controller,
  operation_id : String,
  events : @kept_events.KeptEvents,
  secret_values~ : Array[String] = [],
) -> Array[PostCommitPhaseFailure] noraise {
  let failures : Array[PostCommitPhaseFailure] = []
  for hook in self.hooks {
    hook.after_commit(operation_id, self.told_events(events)) catch {
      err =>
        failures.push({
          name: "after_commit",
          record_name: None,
          record_id: None,
          mutation_kind: None,
          message: post_commit_error_text(err, secret_values),
        })
    }
  }
  failures
}

///|
/// Tells the hooks of a commit of the framework outside a dispatch, as `tell_committed` does. For
/// the engines of the framework: nothing outside this module has a `KeptEvents`.
pub async fn Controller::notify_after_commit(
  self : Controller,
  operation_id : String,
  events : @kept_events.KeptEvents,
) -> Array[PostCommitPhaseFailure] raise RuntimeError {
  self.refuse_within("tell the hooks of a commit")
  self.tell_committed(operation_id, events)
}

///|
/// For an operation whose result has no place for `failures`: raises them as what they are, errors
/// after a commit.
pub fn raise_after_commit(
  operation_id : String,
  failures : Array[PostCommitPhaseFailure],
) -> Unit raise RuntimeError {
  if !failures.is_empty() {
    raise RuntimeError::AfterCommitFailed(operation=operation_id, failures~)
  }
}

///|
/// The text of an error of a handler or a hook that ran after the commit.
fn post_commit_error_text(err : Error, secret_values : Array[String]) -> String {
  let text = match err {
    RuntimeError::ActionFailed(message~, ..)
    | RuntimeError::ActionRejected(message~, ..)
    | RuntimeError::ComputationFailed(message~, ..) => message
    RuntimeError::AdmissionDenied(reason~, ..) => reason
    RuntimeError::Unsupported(message) => message
    _ => err.to_string()
  }
  @text.without_half_pairs(@storage.sanitize_secret_text(text, secret_values))
}
