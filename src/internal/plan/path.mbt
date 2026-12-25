///|
/// One step along a reference: through which column, to which entity.
#derive(Eq, Debug)
pub(all) struct Hop {
  via : String
  to : String
  /// The reference may be absent.
  maybe : Bool
  /// The reference may be changed later: the row read is the one it points at now.
  now : Bool
}

///|
/// A column as told from one row: first the references walked, then the column.
#derive(Eq, Debug)
pub(all) struct Path {
  /// The entity it starts from.
  from : String
  hops : Array[Hop]
  column : String
  /// The type of the column as the author had it in hand.
  ty : TypePlan
}

///|
pub fn Path::text(self : Path) -> String {
  [..self.hops.map(h => h.via), self.column].join(".")
}

///|
/// Which row a part of an expression speaks of.
#derive(Eq, Hash, Debug)
pub(all) enum Row {
  /// The row the rule, the limit or the condition is about, read under its lock.
  Host
  /// The row that caused the rule, as it is now.
  Event
  /// The row that caused the rule, as it was when it did.
  Was
  /// The host after the change, for what the rule gives birth to.
  After
  /// A row read by a policy, a query, or by the check of whose row a payload names.
  Line
  /// A row of another table, in the condition of the `BesidePlan` with this number.
  Beside(Int32)
}
