///|
/// The decision declines, with one of the refusals it said it would use.
pub(all) suberror Declined {
  Declined(@plan.RefusalPlan)
}

///|
/// The code of the application does what it may not: a mistake in it, not an answer to who called. It
/// tells the columns and never a value.
pub(all) suberror Misused {
  Misused(String)
}

///|
/// What a decision may ask while it runs. The number is the place in `AskPlan::reads`. When it is run
/// for good every row it can get is held already, but for `peek`; asked after the decision is over, each raises.
pub(open) trait Port {
  async fn one(Self, Int32, String) -> @plan.Stored?
  async fn one_by(Self, Int32, @plan.Cells) -> @plan.Stored?
  async fn many(Self, Int32, Array[String]) -> Array[@plan.Stored?]
  /// The anchor; the column and the id to leave out.
  async fn all(Self, Int32, String, except~ : (String, String)?) -> Array[
    @plan.Stored,
  ]
  async fn peek(Self, Int32, String) -> @plan.Stored?
  /// The row a rewrite is about. The number is the place in `AskPlan::rewrites`.
  async fn old(Self, Int32, String) -> @plan.Stored?
  /// The layer of the caller that is of this entity.
  fn caller(Self, String) -> String raise
  /// It has looked at this item of the payload, for the loose ends. Counts only under the locks.
  fn took(Self, String) -> Unit raise
  /// Like everything else here, only while the decision is under way.
  fn now(Self) -> Int64 raise
  fn received(Self) -> Int64 raise
  fn digest(Self, String, String) -> String raise
  /// A value the application was given when it was opened.
  fn setting(Self, String) -> @plan.Value raise
  /// The id a row that is still to be handed over will have.
  fn number(Self, String) -> String raise
  fn random_code(Self, length~ : Int32, among~ : String) -> String raise
}

///|
/// What a decision hands over.
#derive(Eq, Debug)
pub(all) enum Given {
  /// The entity, the id `number` gave if it was asked, and the cells. A column that is not given
  /// is an error, not `Null`.
  Append(entity~ : String, id~ : String?, @plan.Cells)
  /// The place in `AskPlan::rewrites`, the row, the version that was read, and the cells.
  Version(rewrite~ : Int32, id~ : String, version~ : Int32, @plan.Cells)
}

///|
/// What has become of a row in one dispatch.
#derive(Eq, Debug)
pub(all) enum Became {
  Born
  Changed
  Removed
}

///|
/// What a dispatch has done to one row, as the record of it tells.
#derive(Eq, Debug)
pub(all) struct ToldChange {
  row : @plan.RowKey
  what : Became
  /// The rules that put it there or took it away; none where it was only changed.
  by : Array[String]
  /// The cells that have become something else. Of a new row only those that did after its birth, as the
  /// others stand in the row; of one that was removed all of them, as they were last.
  cells : Array[ToldCell]
}

///|
#derive(Eq, Debug)
pub(all) struct ToldCell {
  column : String
  by : Array[String]
  /// Personal data, something taken out of it, or a secret: it is told that it has changed, and both
  /// values are `Null`.
  hidden : Bool
  was : @plan.Value
  now : @plan.Value
}

///|
/// What whoever is told after the commit is told.
pub(all) struct Told {
  what : String
  who : String
  at : Int64
  /// Reads the record of it, each time it is asked.
  changes : async () -> Array[ToldChange]
}

///|
pub(all) enum Code {
  /// The payload in full. It is run several times, and each time is given its own way to read: tried
  /// first without locks where it has guarded reads, then under them, twice in a test. It keeps
  /// nothing from one time to the next.
  Decide(async (&Port, @plan.Cells) -> Array[Given])
  Judge((@plan.Value, @plan.Value) -> Bool raise)
}

///|
pub type Codes = Map[@plan.CodeKey, Code]

///|
/// One attempt at something another system is to do.
pub(all) struct Sending {
  /// The same at every attempt, for the same process and the same row.
  key : String
  /// From 1 on.
  attempt : Int32
  /// Personal data and secrets are in it as they are: it is not to be written down.
  content : Json
}

///|
/// What the other side says. That it is not known what became of it is told by raising.
#derive(Eq, Debug)
pub(all) enum Reply {
  Completed(@plan.Cells)
  Failed(code~ : String, message~ : String)
  /// It has it; what comes of it is told later.
  Accepted
}

///|
/// Who does what a process asks for.
pub(all) struct Handler {
  process : String
  send : async (Sending) -> Reply
  /// By the key. There is one exactly when the process says that it looks again.
  look_up : (async (String) -> Reply)?
}
