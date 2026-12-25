// Still to come, as they need words `model` does not have yet: the settings `Trial::open` takes,
// `answers` and `goes_silent`.

///|
/// An application open for a test. Keys, large objects and the other side of every process are made
/// up in memory.
pub struct Trial {
  priv app : @app.App
  priv door : @model.Door
}

///|
pub fn Trial::app(self : Trial) -> @app.App {
  self.app
}

///|
pub fn Trial::door(self : Trial) -> @model.Door {
  self.door
}

///|
/// Opens it on an empty database and stamps that as one for tests: `App::open` refuses it from then
/// on, and this refuses any that is not empty.
pub async fn Trial::open(
  modules : Array[@model.Module],
  store~ : @app.Store,
  starts_at~ : @model.Time,
) -> Trial raise @app.Rejected {
  abort("not written yet")
}

///|
/// One column of a row that is put there.
pub struct Holds[E] {
  priv column : String
  priv value : @plan.Value
}

///|
/// Any column that is stored, those the kernel stamps too.
pub fn[E, T, K : @model.Stored] holds(
  column : @model.Field[E, T, K],
  value : T,
) -> Holds[E] {
  abort("not written yet")
}

///|
/// Puts one row there, in whatever state. No rule, no request and no record of a look comes of it.
/// Its types, references, keys, checks and gates are made sure of, and computed columns are worked
/// out: what a test starts from has to be something that could be.
pub async fn[E] Trial::seed(
  self : Trial,
  entity : @model.Entity[E],
  cells : Array[Holds[E]],
) -> @model.Id[E] {
  raise @run.Broken("not written yet")
}

///|
/// Puts the clock forward and does all that falls due or is to be sent on the way.
pub async fn Trial::pass(self : Trial, by : @model.Span) -> Unit {
  raise @run.Broken("not written yet")
}

///|
/// What a test has left open.
pub struct LooseEnds {
  /// Taken in and used by nobody, or used where it was said to be kept for the record alone.
  payload : Array[String]
  /// Rows that were read or written after everything was locked, and were not.
  unlocked : Array[String]
}

///|
pub fn LooseEnds::none(self : LooseEnds) -> Bool {
  self.payload is [] && self.unlocked is []
}

///|
/// Asked at the end of a test: what was declared and never used, and what the kernel has found
/// wrong with itself.
pub async fn Trial::loose_ends(self : Trial) -> LooseEnds {
  raise @run.Broken("not written yet")
}
