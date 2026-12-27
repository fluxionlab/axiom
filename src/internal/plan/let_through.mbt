// What an author lets through although the framework would stop it, or look twice at it, elsewhere, and why.
//
// Whether something is let through goes by whether its word was written, and by nothing else: `even_late=""` lets
// through as `even_late="it is only shown"` does. Whether a reason was given for it is told here alone.

///|
/// The reason, where there is one. What nobody can see is none.
pub fn reason(why : String) -> String? {
  if @text.is_blank(why) {
    None
  } else {
    Some(why)
  }
}

///|
/// Something that is let through, where, and why; `why` may say nothing.
#derive(Eq, Debug)
pub(all) struct LetThrough {
  /// The name it is known by; of what is given, that of whatever it is given to and of each item on the way.
  at : Array[String]
  what : Let
  why : String
  /// It is said of the type of a column or of a claim, or of what is in it: the type is told with its reasons.
  at_type : Bool
}

///|
/// What is not told here is told in its own place in the listing: an entity of which no record is kept, a set that
/// others may come into, an answer that comes late, a value that is read when it is sent, a caller who always counts,
/// a row that has nothing to do with the others.
#derive(Eq, Debug)
pub(all) enum Let {
  /// It holds free text, and is said not to be about a person (`not_personal`).
  NotPersonal
  /// It points at a row of this entity by a reference that can change, and no row tells that it has
  /// (`points_to`).
  PointsElsewhere(String)
  /// One who no longer counts is let through, where the answer would be one of these codes (`even_if_not_live`).
  NoLongerCounts(Array[String])
  /// These columns of the entity are taken as they were before, though the same dispatch may change them (`as_read`).
  AsBefore(String, Array[String])
  /// Which rows of this entity there are is taken as it was before, though another rule may make or remove one
  /// (`as_read`, of a rule).
  RowsAsBefore(String)
  /// The decision goes by all the rows of this entity there are, and what follows from it may add one (`may_grow`).
  MayGrow(String)
  /// The rows of this entity are gone through, and nobody says which is first (`any_order`).
  AnyOrder(String)
  /// Only so many of them, whichever they are (`any_few`).
  AnyFew(String, Int32)
  /// What others have made of the column in between is lost (`over_what_came_between`).
  WrittenOver(String, String)
  /// These columns are not copied with the rest of their group (`left_out`).
  NotCopied(String)
  /// The other side is never asked what became of a request (`never_look_up`).
  NeverAsked
  /// An answer that says the opposite of the one before it is only kept (`turned_only_recorded`).
  OnlyKeptWhereTurned
  /// What could not be done is only kept, and nobody has to look at it (`unfinished_only_kept`).
  NobodyLooks
  /// Whoever this is never turns out to have an account (`contact_without_accounts`).
  NeverSignsUp
  /// Which account he is, another says, and not he himself (`on_behalf`).
  SaidByAnother
  /// The policy shows this although the row it is a column of may be hidden (`even_if_hidden`).
  ShownThoughHidden(String)
  /// It goes by the moment it is done, however late that is (`even_late`).
  HoweverLate
  /// In one of its cases a rule does nothing (`skip`).
  Skipped
}
