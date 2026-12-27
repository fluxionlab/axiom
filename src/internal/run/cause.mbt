///|
/// What a dispatch starts from.
pub(all) enum Cause {
  /// Somebody, or the application itself, asks for an interaction. `seen`: by the item, the version of the row he has
  /// looked at, as `@plan.version_text` writes it.
  Asked(
    interaction~ : String,
    by~ : @plan.ByPlan,
    cells~ : @plan.Cells,
    seen~ : Map[String, String],
  )
  /// Another system reports what has happened there. `received` is the id it is kept under already.
  Reported(
    received~ : String,
    interaction~ : String,
    by~ : @plan.ByPlan,
    cells~ : @plan.Cells,
  )
  /// The other side has answered a request for this row; or, with nothing received, all attempts
  /// are used up. `against`: the id of the earlier answer that was done and says the opposite. It is
  /// asked again under the lock on the row; when it is no longer so, nothing is done, and it is
  /// `nowhere`.
  Answered(
    received~ : String?,
    process~ : String,
    host~ : @plan.RowKey,
    against~ : String?,
    Answer,
  )
  /// The moment in the column of this row has come.
  Due(timer~ : String, host~ : @plan.RowKey, at~ : Int64)
}

///|
#derive(Eq, Debug)
pub(all) enum Answer {
  Completed(@plan.Cells)
  Failed(code~ : String, message~ : String)
  /// No attempt has told what became of it: the row goes to `ProcessPlan::unknown`.
  Unknown
}

///|
/// What came of a dispatch.
#derive(Eq, Debug)
pub(all) struct Outcome {
  /// The id of its event; none where it wrote nothing.
  event : String?
  /// The row the interaction is about, and its state where that may be told.
  result : (@plan.RowKey, String?)?
  /// The row that was there already, and the columns of it that are handed back. It need not be the one the
  /// interaction is about: that is told only where its state is.
  given : (@plan.RowKey, @plan.Cells)?
  born : Array[@plan.RowKey]
  /// Which version they are now: the rows that were born, and those of which he said which version he had
  /// looked at. Of no other: nobody made sure that he knows what is in it.
  versions : Map[@plan.RowKey, Int32]
  /// This is the answer of the first time.
  replayed : Bool
  /// An answer or a due date for a row that is gone or has gone on, and no rule for that.
  nowhere : Bool
}
