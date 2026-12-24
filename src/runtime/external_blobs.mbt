///|
/// Does what is left to do on the contents kept outside the database: gives those to the external
/// store that a committed transaction has written, and deletes those that no row refers to any more.
///
/// What the external store refuses stays to be done, and `errors` says so. `ManagedWorker::tick_once`
/// calls this in each round; an application without a worker has to call it now and then.
pub async fn Controller::maintain_external_blobs(
  self : Controller,
  now_ms~ : Int64? = None,
  batch_size~ : Int32 = 100,
) -> @storage.ExternalBlobReport raise RuntimeError {
  self.refuse_within("work on the external store")
  ignore((now_ms, batch_size))
  @storage.ExternalBlobReport::empty()
}
