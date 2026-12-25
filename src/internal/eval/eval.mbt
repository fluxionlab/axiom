///|
/// Why there is no value.
#derive(Eq, Debug)
pub(all) suberror Short {
  /// The row at the end of these references was not read: the caller has to fetch what `needed`
  /// names before it asks. An error of the kernel.
  NotRead(@plan.Row, Array[@plan.Hop])
  /// The parts do not go together. The checks keep this out: an error of the kernel.
  Wrong(String)
}

///|
/// The rows an expression speaks of, as whoever asks has them in hand.
pub(open) trait View {
  /// The id of the row; `NotRead` where there is no such row here.
  fn id(Self, @plan.Row) -> String raise Short
  /// The value at the end of the path. `Null` where a reference on the way is absent.
  fn cell(Self, @plan.Row, @plan.Path) -> @plan.Value raise Short
  fn my_id(Self) -> String raise Short
  fn mine(Self, @plan.Path) -> @plan.Value raise Short
  fn claim(Self, String) -> @plan.Value raise Short
  fn is_live(Self, @plan.WhoPlan, String) -> Bool raise Short
  /// Milliseconds. The one moment of the dispatch.
  fn now(Self) -> Int64 raise Short
  /// The digest of the text with the key of this name.
  fn digest(Self, String, String) -> String raise Short
  /// The moment what is being done was received.
  fn received(Self) -> Int64 raise Short
  fn setting(Self, String) -> @plan.Value raise Short
  /// A column of what the other side has answered.
  fn answer(Self, String) -> @plan.Value raise Short
  /// Whether the row was born in this dispatch.
  fn newborn(Self, @plan.Row) -> Bool raise Short
  /// How many rows there are in the set. Whoever has not counted them says `Wrong`.
  fn how_many(Self, @plan.SetPlan) -> Int64 raise Short
}

///|
/// `Arg`, `IfGiven`, `Beside` and `OrHidden` belong to queries and policies and are worked out by the
/// database: here each is `Wrong`, which ends in `Broken`, and never a value.
pub fn value(x : @plan.Ast, view : &View) -> @plan.Value raise Short {
  raise Wrong("not written yet")
}

///|
/// The same of a condition. Only `true` holds: neither no value nor an erased one does.
pub fn holds(x : @plan.Ast, view : &View) -> Bool raise Short {
  raise Wrong("not written yet")
}

///|
/// Which rows it needs, told from which: every reference walked, each once, the shorter before the
/// longer. The rows `is_live` asks of are among them.
pub fn needed(x : @plan.Ast) -> Array[(@plan.Row, Array[@plan.Hop])] {
  abort("not written yet")
}

///|
/// Which of two comes first: `Null` before everything, texts by their code points.
pub fn compare(a : @plan.Value, b : @plan.Value) -> Int32 raise Short {
  raise Wrong("not written yet")
}
