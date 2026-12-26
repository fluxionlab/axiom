///|
/// One thing that is sent to the other side.
#derive(Eq, Debug)
pub(all) struct SentPlan {
  name : String
  ty : TypePlan
  value : Ast
  /// Read again at every attempt instead of kept with the request, and why. Personal data,
  /// what was taken out of it, and secrets are always read again: a request has no place for them.
  anew : String?
}

///|
#derive(Eq, Debug)
pub(all) enum LookUpPlan {
  /// Milliseconds.
  Every(Int64)
  Never(String)
}

///|
#derive(Eq, Debug)
pub(all) enum LatePlan {
  /// An answer that comes when the row has gone on.
  Rules(completed~ : Array[StepPlan], failed~ : Array[StepPlan])
  OnlyRecorded(String)
  /// Nothing was said, for nothing else should take the row away. If it comes to that, it has nowhere
  /// to go and somebody is to look at it.
  Unsaid
}

///|
/// An answer that says the opposite of the one that was done before it. The steps are about the row
/// that has sent the request, in whatever state it is, and none of them has an arm that refuses.
/// Somebody is to look at it all the same.
#derive(Eq, Debug)
pub(all) enum TurnedPlan {
  /// `completed`: it was said to have failed before, and now to be done; `failed` the other way round.
  /// One of them may be empty: that way it is only recorded.
  Rules(completed~ : Array[StepPlan], failed~ : Array[StepPlan])
  OnlyRecorded(String)
}

///|
/// Something another system does for a row of ours.
#derive(Eq, Debug)
pub(all) struct ProcessPlan {
  name : String
  entity : String
  /// The column of the state, and the states in which the request is out.
  column : String
  starts : Array[String]
  sends : Array[SentPlan]
  /// How many attempts in all, and the milliseconds within which they are made.
  times : Int32
  within : Int64
  /// Where the row goes when no attempt has told what became of it.
  unknown : String
  look_up : LookUpPlan
  receipt : Array[ItemPlan]
  /// What holds among the items of an answer. They ask of nothing else.
  checks : Array[CheckPlan]
  completed : Array[StepPlan]
  /// Of a failure `Event` has two columns: `code` and `message`.
  failed : Array[StepPlan]
  turned : TurnedPlan
  late : LatePlan
}

///|
/// Rules that are done when the moment in a column has come.
#derive(Eq, Debug)
pub(all) struct TimerPlan {
  name : String
  entity : String
  at : String
  /// It falls due only while this holds.
  while_ : Ast
  steps : Array[StepPlan]
}

///|
/// Who sees what came to nothing, and how often it is tried before that.
#derive(Eq, Debug)
pub(all) struct UnfinishedPlan {
  who : WhoPlan?
  why : String
  tries : Int32
  /// Milliseconds.
  apart : Int64
}

///|
/// Somebody without an account, and how it is known which account he turned out to be.
#derive(Eq, Debug)
pub(all) struct ContactPlan {
  entity : String
  same_as : String
  contact : String
  account : String
  while_ : (String, Array[String])?
  on_behalf : String?
  never : String?
}
