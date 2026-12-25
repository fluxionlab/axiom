///|
/// Does what is left to do on the contents kept outside the database: gives those to the external
/// store that a committed transaction has written, and deletes those that no row refers to any more.
///
/// A content is first given to it right after the transaction, and an erasure has what it let go of
/// deleted right away. What the external store refused then, what was left when the process ended,
/// and what other writes have let go of is done here; what it refuses now stays to be done, and
/// `errors` says so. `ManagedWorker::tick_once` calls this in each round; an application without a worker has
/// to call it now and then.
pub async fn Controller::maintain_external_blobs(
  self : Controller,
  now_ms~ : Int64? = None,
  batch_size~ : Int32 = 100,
) -> @storage.ExternalBlobReport raise RuntimeError {
  self.refuse_within("work on the external store")
  self.work_on_external_blobs(
    now_ms.unwrap_or(self.clock.now_ms()),
    batch_size,
    None,
  )
}

///|
async fn Controller::work_on_external_blobs(
  self : Controller,
  now_ms : Int64,
  batch_size : Int32,
  only : Array[String]?,
) -> @storage.ExternalBlobReport raise RuntimeError {
  self.storage.maintain_external_blobs(
    @kernel.Cap::mint(),
    self.driver,
    now_ms,
    batch_size,
    async fn(tx, uris) {
      let in_use : Array[String] = []
      for hook in self.hooks {
        in_use.append((hook.external_blobs_in_use)(tx, uris))
      }
      in_use
    },
    only=only.map(uris => uris[:]),
  ) catch {
    err => raise lift_runtime_error("maintain_external_blobs", err)
  }
}

///|
/// The first try at the contents that a transaction which has just committed has made rows refer to
/// (`written`), and at those that the rows it erased have let go of. What fails is left to
/// `maintain_external_blobs`. Of what is still in the external store though it was to be erased,
/// the caller is told; a content that the store has not taken yet is safe in the database.
async fn Controller::work_on_blobs_of_committed(
  self : Controller,
  written : Array[String],
  let_go : Array[String],
  secret_values : @secret_values.SecretValues,
) -> Array[PostCommitPhaseFailure] noraise {
  let uris = [..written, ..let_go]
  if uris.is_empty() {
    return []
  }
  let failed = (message : String) => PostCommitPhaseFailure::{
    name: "external_blob_delete",
    record_name: None,
    record_id: None,
    mutation_kind: None,
    message,
  }
  try
    self.work_on_external_blobs(self.clock.now_ms(), uris.length(), Some(uris))
  catch {
    err if !let_go.is_empty() =>
      [failed(post_commit_error_text(err, secret_values))]
    _ => []
  } noraise {
    report =>
      [
        ..report.errors
        .filter(error => error.deleting)
        .map(error => {
          failed(
            "'\{error.uri}' was not deleted from the external store: " +
            secret_values.redact(error.message),
          )
        }),
        ..Set::from_iter(let_go.iter().filter(@storage.is_earlier_blob_uri))
        .iter()
        .map(uri => {
          failed(
            "'\{uri}' was not deleted from the external store: an earlier version has kept it, and the framework does not know who else refers to it. Delete it there yourself",
          )
        }),
      ]
  }
}
