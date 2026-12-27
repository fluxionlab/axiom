///|
/// What has to hold before the decision, of a row found the way a rule finds its own.
#derive(Eq, Debug)
pub(all) struct NeedPlan {
  entity : String
  find : FindPlan
  cond : Ast
  or_refuse : RefusalPlan
  /// The value before the dispatch is what is meant, and why.
  as_read : String?
}

///|
#derive(Eq, Debug)
pub(all) enum OncePlan {
  /// One caller and these items: the same thing asked again.
  PerCaller(Array[String])
  /// One and the same report, whoever hands it over; the second list may differ between two tellings.
  Reported(Array[String], sent_as~ : Array[String])
}

///|
#derive(Eq, Debug)
pub(all) enum OutcomePlan {
  /// The state of the one row of this entity that it gave birth to or came upon.
  StateOf(entity~ : String, column~ : String)
  /// The same; of a row that was there before only the id may be told.
  StateOrNumber(entity~ : String, column~ : String)
  /// Nothing but that it is done; these columns are left out of account.
  Done(ignoring~ : Array[(String, String)])
}

///|
/// What a decision may read, and what is made sure of about it. The place in `AskPlan::reads` is its
/// number: the code asks by it.
#derive(Eq, Debug)
pub(all) enum GuardedPlan {
  /// One row, by its id or by one of its keys.
  One(
    entity~ : String,
    key~ : Int32?,
    columns~ : Array[String],
    as_read~ : Array[(String, String)],
  )
  /// All the rows that point at one.
  All(
    entity~ : String,
    within~ : String,
    /// Only the rows for which this holds, told as in `EachPlan`: the others are neither locked nor
    /// handed over.
    where_~ : Ast?,
    may_leave_out~ : Array[String],
    order~ : Array[(String, Bool)],
    columns~ : Array[String],
    as_read~ : Array[(String, String)],
    /// Why it is right that what follows from the decision adds a row it would have gone by.
    may_grow~ : String?,
  )
  /// Read and not held: it may be out of date when the dispatch commits, and why that is no harm.
  Peek(entity~ : String, columns~ : Array[String], why~ : String)
}

///|
/// A row the decision writes as a whole, from the version it has read.
#derive(Eq, Debug)
pub(all) struct RewritePlan {
  entity : String
  columns : Array[String]
  /// Written without having looked at the old one, and why.
  blind : String?
}

///|
/// An interaction, all of it.
#derive(Eq, Debug)
pub(all) struct AskPlan {
  name : String
  who : WhoPlan
  items : Array[ItemPlan]
  checks : Array[CheckPlan]
  needs : Array[NeedPlan]
  once : OncePlan?
  outcome : OutcomePlan
  appends : Array[String]
  /// Of these at most one row.
  ones : Array[String]
  reads : Array[GuardedPlan]
  rewrites : Array[RewritePlan]
  /// The codes its decision refuses with.
  refuses : Array[RefusalPlan]
  digests : Array[String]
  steps : Array[StepPlan]
  /// It has a decision among the code.
  decides : Bool
}
