///|
/// What one round of work on the contents kept outside the database has done, and what it left.
#derive(Eq, Debug)
pub(all) struct ExternalBlobReport {
  /// Contents given to the external store.
  uploaded : Int32
  /// Contents deleted from it.
  deleted : Int32
  /// Contents that are still to be given to the store or to be deleted from it: a later round tries
  /// them again.
  left : Int64
  /// One text for each of them that failed in this round.
  errors : Array[String]
}

///|
pub fn ExternalBlobReport::empty() -> ExternalBlobReport {
  { uploaded: 0, deleted: 0, left: 0L, errors: [], }
}
