///|
/// What a query has brought: its shows in their order, for each row.
#derive(Eq, Debug)
pub(all) struct Page {
  rows : Array[Seen]
  /// Where the next page starts; none where this was the last.
  next : String?
}

///|
#derive(Eq, Debug)
pub(all) struct Seen {
  id : String
  version : Int32
  shows : Array[Shown]
}

///|
#derive(Eq, Debug)
pub(all) enum Shown {
  Value(@plan.Value)
  Hidden
}
