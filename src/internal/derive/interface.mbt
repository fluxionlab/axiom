///|
/// What becomes of one derived column.
#derive(Eq, Debug)
pub(all) enum Move {
  /// It grows by this, or shrinks.
  Add(@plan.Value)
  /// It becomes this: the row is later, or earlier, than the one it was taken from.
  Put(value~ : @plan.Value, by~ : @plan.Value, from~ : String)
  /// The row it was taken from no longer counts. Whoever asks reads the rows again and calls `pick`.
  Again
}

///|
/// The derived column of one row that a change touches.
#derive(Eq, Debug)
pub(all) struct Touch {
  host : @plan.RowKey
  column : String
  becomes : Move
}

///|
/// What the change of one source row does to one derived column: nothing, or one touch, or two where
/// the row has gone from one host to another. `was` and `now` see the row as `Line`, before and
/// after; none where it is not there. `current` is what an earliest or latest column holds now: the
/// value it goes by, and the id it was taken from.
///
/// The rules ask through this while the dispatch runs, and what is landed comes from it too, so
/// that a rule never sees another number than the one that is written.
pub fn touched(
  derived : @plan.DerivedPlan,
  row : @plan.RowKey,
  was~ : &@eval.View?,
  now~ : &@eval.View?,
  current : (String) -> (@plan.Value, String)? raise @eval.Short,
) -> Array[Touch] raise @eval.Short {
  raise Wrong("not written yet")
}

///|
/// The first or the last of these rows by the order of the column, the id last of all.
pub fn pick(
  derived : @plan.DerivedPlan,
  rows : Array[(String, &@eval.View)],
) -> (@plan.Value, String)? raise @eval.Short {
  raise Wrong("not written yet")
}

///|
/// The columns of this entity some derived column is computed from, or filtered by: a change of any
/// other touches nothing.
pub fn watched(program : @plan.Program, entity : String) -> Array[String] {
  abort("not written yet")
}
