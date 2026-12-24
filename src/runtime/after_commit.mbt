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
/// The events of a transaction for the caller: its own, so that what it does to them reaches
/// nobody else.
fn Controller::told_events(
  self : Controller,
  events : @kept_events.KeptEvents,
) -> Array[@storage.RecordMutationEvent] {
  events.for_application(self.told_row())
}

///|
/// Tells every hook that the transaction of `operation_id` has committed.
///
/// What was written stays written whatever a hook makes of it, so an error of one is not an error
/// of the operation: the next hook is told all the same, and the errors are given back.
async fn Controller::tell_committed(
  self : Controller,
  operation_id : String,
  events : @kept_events.KeptEvents,
  secret_values~ : @secret_values.SecretValues = @secret_values.SecretValues::new(),
) -> Array[PostCommitPhaseFailure] noraise {
  let failures : Array[PostCommitPhaseFailure] = []
  let told_row = self.told_row()
  for hook in self.hooks {
    hook.after_commit.tell(operation_id, events, told_row) catch {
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
/// the engines of the framework, which come here only out of a `Committed`: nothing outside this
/// module has that or a `KeptEvents`.
pub async fn Controller::notify_after_commit(
  self : Controller,
  operation_id : String,
  events : @kept_events.KeptEvents,
) -> Array[PostCommitPhaseFailure] noraise {
  self.tell_committed(operation_id, events)
}

///|
/// For an operation whose result has no place for the errors after its commit: tells the hooks, and
/// raises what fails as what it is, `AfterCommitFailed`. `operation_id` names the operation by its
/// result. Without `also_of_nothing` the hooks are not told of a commit that wrote nothing.
async fn[T] Controller::value_of_committed(
  self : Controller,
  committed : @committed.Committed[(T, Array[@storage.RecordMutationEvent])],
  operation_id : (T) -> String,
  also_of_nothing~ : Bool = true,
) -> T raise RuntimeError {
  let (value, operation, failures) = committed.then(async fn(done) noraise {
    let (value, events) = done
    let operation = operation_id(value)
    if events.is_empty() && !also_of_nothing {
      return (value, operation, [])
    }
    let events = @kept_events.KeptEvents::new(events)
    (value, operation, self.tell_committed(operation, events))
  })
  if !failures.is_empty() {
    raise RuntimeError::AfterCommitFailed(operation~, failures~)
  }
  value
}

///|
/// Deletes from the external store what a committed erasure has left without a row. Every object
/// is asked for once, whatever becomes of the others: one that is still there is a failure that
/// names it. `asked` is what the same commit has been asked for already.
async fn Controller::delete_blobs_of_committed(
  self : Controller,
  blobs : Array[@storage.ExternalBlobDescriptor],
  asked~ : Map[String, Bool] = Map([]),
  secret_values~ : @secret_values.SecretValues = @secret_values.SecretValues::new(),
) -> Array[PostCommitPhaseFailure] noraise {
  let failures : Array[PostCommitPhaseFailure] = []
  guard self.storage.blob_store(@kernel.Cap::mint()) is Some(store) else {
    return failures
  }
  for blob in blobs {
    if asked.contains(blob.uri) {
      continue
    }
    asked.set(blob.uri, true)
    ignore(store.delete(blob.uri)) catch {
      err =>
        failures.push({
          name: "external_blob_delete",
          record_name: None,
          record_id: None,
          mutation_kind: None,
          message: "'\{blob.uri}' was not deleted from the external store: " +
          post_commit_error_text(err, secret_values),
        })
    }
  }
  failures
}

///|
/// The removal of expired rows that follows a dispatch (`run_retention_after_dispatch`).
async fn Controller::retention_after_dispatch(
  self : Controller,
  secret_values : @secret_values.SecretValues,
) -> EntityRetentionHookOutcome noraise {
  try self.maintain_entity_retention() catch {
    err => {
      let error = redact_runtime_error(err, secret_values)
      let cause = match error {
        RetentionIncomplete(error~, ..) => error
        _ => error
      }
      Failed(error~, message=post_commit_error_text(cause, secret_values))
    }
  } noraise {
    report => Complete(report)
  }
}

///|
/// The errors of the removal that followed a dispatch, for an operation that tells of the dispatch
/// but gives no `DispatchResult`.
pub fn EntityRetentionHookOutcome::failures(
  self : EntityRetentionHookOutcome,
) -> Array[PostCommitPhaseFailure] {
  let (told, error) : (Array[PostCommitPhaseFailure], String?) = match self {
    Complete(report) => (report.post_commit_failures, None)
    Failed(error=RetentionIncomplete(report~, ..), message~) =>
      (report.post_commit_failures, Some(message))
    Failed(message~, ..) => ([], Some(message))
  }
  match error {
    None => told.copy()
    Some(message) =>
      [
        ..told,
        {
          name: "entity_retention",
          record_name: None,
          record_id: None,
          mutation_kind: None,
          message,
        },
      ]
  }
}

///|
/// The text of an error of a handler or a hook that ran after the commit.
fn post_commit_error_text(
  err : Error,
  secret_values : @secret_values.SecretValues,
) -> String {
  let text = match err {
    RuntimeError::ActionFailed(message~, ..)
    | RuntimeError::ActionRejected(message~, ..)
    | RuntimeError::ComputationFailed(message~, ..) => message
    RuntimeError::AdmissionDenied(reason~, ..) => reason
    RuntimeError::Unsupported(message) => message
    _ => err.to_string()
  }
  @text.without_half_pairs(secret_values.redact(text))
}
