///|
/// The tables of one application in one kind of database: how each column is kept, bound and read.
pub struct Tables {
  priv program : @plan.Program
  priv dialect : @driver.Dialect
}

///|
pub fn Tables::new(
  program : @plan.Program,
  dialect : @driver.Dialect,
) -> Tables {
  { program, dialect, }
}

///|
/// Makes what is missing in an empty database, and makes sure of one that is not: it belongs to
/// this engine; every table that is used, the kernel's too, is in `current_schema()` and not merely
/// found along the `search_path`; its columns, keys, references and indexes are those declared; and
/// it is stamped as a database for tests exactly when `env.in_test`, where only an empty one will do.
/// Anything else is `Broken`, with all that is wrong. `App::open` calls it before anything else
/// touches the database.
///
/// Then the fingerprint: a new one takes the place of the current one, once the dispatches under
/// way are over. One that was current before and has been replaced changes nothing, unless
/// `take_back` says that the older version is wanted again.
pub async fn Tables::open(
  self : Tables,
  env : @run.Env,
  take_back~ : Bool,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The first thing in every transaction that dispatches: a shared lock on the fingerprint, and in a
/// statement of its own whether it is still ours. If not, `Outdated`. Keeping what was received
/// does not ask it.
pub async fn Tables::still_current(
  self : Tables,
  env : @run.Env,
  tx : &@driver.TransactionConn,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// What stands between `SELECT` and `FROM` for a whole row, each column with `alias.` before it.
/// Derived columns that are kept are among them; a `Lookup` is not.
pub fn Tables::columns(
  self : Tables,
  entity : String,
  alias_ : String,
) -> String {
  abort("not written yet")
}

///|
/// The row that `columns` has brought. What does not fit its type is `Broken`.
pub fn Tables::read(
  self : Tables,
  entity : String,
  row : @driver.SqlRow,
) -> @plan.Stored raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// A value as a parameter. A decimal goes as text and is cast by `parameter`.
pub fn Tables::bind(
  self : Tables,
  ty : @plan.TypePlan,
  value : @plan.Value,
) -> @driver.SqlValue raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// How the parameter with this number stands in a statement: `$3`, or `$3::numeric(12,2)`.
pub fn Tables::parameter(
  self : Tables,
  ty : @plan.TypePlan,
  number : Int32,
) -> String {
  abort("not written yet")
}

///|
/// One value from a column of a row.
pub fn Tables::value(
  self : Tables,
  ty : @plan.TypePlan,
  value : @driver.SqlValue,
) -> @plan.Value raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Which declaration a violation is of. The names are made here, so they are only taken apart here.
pub fn Tables::stop_of(self : Tables, error : @driver.DriverError) -> @run.Stop {
  abort("not written yet")
}

///|
/// Which rule did it, and which of its arms; the decision is `decide`. For the log and for errors.
#derive(Eq, Debug)
pub(all) struct Origin {
  rule : String
  arm : Int32
}

///|
/// What becomes of one row, everything put together: its own columns, the derived ones, those that
/// are erased. `was` and `now` are whole rows. A column that is the same in both is not written.
/// Neither the version nor the event is told: `land` writes both.
pub(all) enum Write {
  Born(@plan.RowKey, now~ : @plan.Cells, by~ : Array[Origin])
  /// `adds`: of the columns that are counts and sums, by how much; written as `c = c + ?`. `now` has
  /// what they come to.
  Changed(
    @plan.RowKey,
    was~ : @plan.Cells,
    now~ : @plan.Cells,
    adds~ : @plan.Cells,
    by~ : Array[Origin],
  )
  Removed(@plan.RowKey, was~ : @plan.Cells, by~ : Array[Origin])
}

///|
#derive(Eq, Hash, Debug)
pub(all) struct Owner {
  /// The entity he has a row of.
  kind : String
  id : String
}

///|
/// Personal data of a payload or an answer, kept apart so that it can be erased.
#derive(Eq, Debug)
pub(all) struct PersonalItem {
  /// Where it stands in the payload, the names joined by `.`, a place in a list as its number.
  item : String
  value : @plan.Value
  /// Whose it is, told by the column it went into. An item that went into none is not here.
  owner : Owner
}

///|
/// The row of `_Event_`.
pub(all) struct EventRow {
  id : String
  cause : @plan.RootKey
  /// Every layer: the entity and the id. Empty when the application itself did it.
  layers : Array[Owner]
  /// The event that led to this one, when one did.
  from : String?
  received_at : Int64
  done_at : Int64
  /// Personal data and secrets stand as `Gone`: something was given. Whoever reads the event puts
  /// back what `_Personal_` still has.
  payload : @plan.Cells
  /// The report or the answer this event has done. Its personal data stay under that one.
  received : String?
  result : (@plan.RowKey, String?)?
  /// The settings a rule or the decision has asked for, and what they were.
  settings : @plan.Cells
  /// The interaction, the caller and the items of `OncePlan`; unique.
  once_key : String?
  payload_digest : String?
}

///|
/// What is to be sent to the other side.
#derive(Eq, Debug)
pub(all) struct Request {
  process : String
  host : @plan.RowKey
  /// The how manieth time the row has come into a state in which it is sent.
  entry : Int32
  /// Without what is read anew: personal data and secrets never stand here.
  content : @plan.Cells
}

///|
/// How something received has ended.
#derive(Eq, Debug)
pub(all) enum Conclusion {
  Done
  Refused(@plan.RefusalPlan)
  GaveUp
  /// The same report as an earlier one, with something else in it.
  Differs
  /// Somebody has closed it, and why.
  Closed(String)
}

///|
#derive(Eq, Debug)
pub(all) struct Trouble {
  kind : String
  /// The declaration it is about, and the row when there is one.
  at : String
  row : @plan.RowKey?
  /// The moment that had come, for a timer: each is a trouble of its own.
  due : Int64?
}

///|
/// What the kernel keeps of a timer beside the row: for which moment it has gone off last, or none
/// when the row has left what the timer goes by.
#derive(Eq, Debug)
pub(all) struct Fired {
  row : @plan.RowKey
  timer : String
  at : Int64?
}

///|
/// All that a dispatch writes. A dispatch that writes none of it is not landed at all.
pub(all) struct Landing {
  held : @hold.Held
  event : EventRow
  writes : Array[Write]
  /// Of what was received only the owner is still to be filled in, and what is not here is dropped.
  personal : Array[PersonalItem]
  requests : Array[Request]
  concludes : (String, Conclusion)?
  /// Whom the dispatch erases. The rows with something of his are among the `writes` already.
  erased : Array[Owner]
  troubles : Array[Trouble]
  /// Written in the statement of the row where it is among the `writes`, otherwise for this alone. The
  /// row has to be held for a change.
  fired : Array[Fired]
}

///|
#derive(Eq, Debug)
pub(all) struct Wrote {
  row : @plan.RowKey
  /// How many statements wrote the row, the one that puts it aside not counted. Never but 1.
  statements : Int32
  aside : Bool
  version : Int32
}

///|
pub(all) struct Landed {
  wrote : Array[Wrote]
  /// A large object is to be taken away: after the commit a `blob_round` is worth while.
  blobs : Bool
}

///|
/// Writes all of it into the transaction of `held`, or raises and has the caller roll back.
///
/// Before the first statement that writes: no row stands twice; every row that is changed is held
/// with `Change` at least, one that is removed with `Strong`; every key gained or given up is held.
/// If not, `Broken`. A row that is born is held by nobody, its keys are.
///
/// A key one of whose columns goes from a value to `Gone` is not given up by this dispatch: it still
/// counts as the row's, needs no lock, and the row is never put aside. Another row of the same
/// dispatch that is to have it is refused by that key. From the commit on it is free.
///
/// Each row it has put there it tells to `Held::born`.
pub async fn land(
  env : @run.Env,
  tables : Tables,
  landing : Landing,
) -> Landed raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The rows with something of his, and which of their columns are cleared: found along the
/// references of `held_by`, read without a lock. Whoever erases locks them, asks again, and puts
/// `Gone` into the columns.
pub async fn rows_of(
  tx : &@driver.TransactionConn,
  tables : Tables,
  owner : Owner,
) -> Array[(@plan.RowKey, Array[String])] raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Whether he has been erased: nothing of his may be written any more. Asked under the lock on him.
pub async fn is_erased(
  tx : &@driver.TransactionConn,
  tables : Tables,
  owner : Owner,
) -> Bool raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The next number of the group. Each group has a count of its own that only goes up, so a number
/// is never given twice, not even that of a row that was removed. The parent is held with `Change`;
/// where nothing among `within` is a reference, the row of the count itself is locked here.
pub async fn next_number(
  held : @hold.Held,
  tables : Tables,
  entity : String,
  column : String,
  within : @plan.Cells,
) -> Int64 raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// An event as it is kept, personal data put back where it is still there.
pub(all) struct PastEvent {
  row : EventRow
  born : Array[@plan.RowKey]
}

///|
/// The first event with this key. Asked in a statement of its own, after the key is held.
pub async fn event_by_once(
  tx : &@driver.TransactionConn,
  tables : Tables,
  once_key : String,
) -> PastEvent? raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Something received, as it is kept before anything is done about it.
pub(all) struct Received {
  id : String
  cause : @plan.RootKey
  host : @plan.RowKey?
  /// By which the other system knows it; unique together with the cause.
  their_key : String?
  at : Int64
  by : Array[Owner]
  /// Everything, personal data too: it goes to `_Personal_`, the owner still open. No secrets.
  cells : @plan.Cells
}

///|
/// What has become of something that was to be kept.
#derive(Eq, Debug)
pub(all) enum Kept {
  New
  /// It is there already, under this id, with the same content; and how it has ended, if it has.
  Same(String, Conclusion?)
  /// The one with this id has the same key and another content. Both are kept, the new one
  /// concluded as `Differs`.
  Other(String)
}

///|
/// Keeps it. Whether the content is the same is told by a digest of it, without the columns that
/// `OncePlan` says are the letter's own. Whether it is new is asked and written so that of two at
/// once only one is `New`.
pub async fn keep(
  tx : &@driver.TransactionConn,
  tables : Tables,
  received : Received,
) -> Kept raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The earliest that has not ended and was received no later than this, but for those named.
pub async fn earliest_open(
  tx : &@driver.TransactionConn,
  tables : Tables,
  until~ : Int64,
  but~ : Array[String],
) -> Received? raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// What was received, for doing it: the personal data put back.
pub async fn received(
  tx : &@driver.TransactionConn,
  tables : Tables,
  id : String,
) -> Received? raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Concludes it without a dispatch having done it: refused, given up, differing, closed. One that
/// was done is concluded by `land`.
pub async fn conclude(
  tx : &@driver.TransactionConn,
  tables : Tables,
  id : String,
  conclusion : Conclusion,
  at~ : Int64,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The answer to a request before this one: what it said, and how it has ended.
#derive(Eq, Debug)
pub(all) struct Standing {
  received : String
  completed : Bool
  conclusion : Conclusion?
}

///|
/// The last answer to the request of this row that was received before the one named and is not that
/// one told again. One that somebody has `Closed` does not count: what comes after it is the first.
/// Only one that is `Done` is something the next can say the opposite of; when it is not, somebody
/// has to see to it first.
pub async fn standing(
  tx : &@driver.TransactionConn,
  tables : Tables,
  process~ : String,
  host~ : @plan.RowKey,
  before~ : String,
) -> Standing? raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// For which moment this timer has gone off last for the row. Asked again under the lock.
pub async fn fired_at(
  tx : &@driver.TransactionConn,
  tables : Tables,
  timer~ : String,
  row~ : @plan.RowKey,
) -> Int64? raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Puts something among the troubles without a dispatch. The same one that is still open is there
/// once.
pub async fn note(
  tx : &@driver.TransactionConn,
  tables : Tables,
  trouble : Trouble,
  at~ : Int64,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Those that are open, of this kind.
pub async fn troubles(
  tx : &@driver.TransactionConn,
  tables : Tables,
  kind : String,
) -> Array[Trouble] raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// It is no trouble any more.
pub async fn settle(
  tx : &@driver.TransactionConn,
  tables : Tables,
  trouble : Trouble,
  at~ : Int64,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Writes down that he has handed in a large object, then puts it into the store, and gives the value
/// that goes into a payload. One that no row points at within a day is taken away again, also where
/// it never came to be in the store.
pub async fn put_blob(
  env : @run.Env,
  tables : Tables,
  by~ : Owner?,
  media~ : String,
  body : Bytes,
) -> @plan.Value raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Whether he has handed in all of these himself. A payload that names another is refused with
/// `bad_value`: who has the key would have the content.
pub async fn blobs_are_his(
  tx : &@driver.TransactionConn,
  tables : Tables,
  by~ : Owner?,
  keys : Array[String],
) -> Bool raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// The content, or none from the moment it is to be taken away.
pub async fn blob_body(
  env : @run.Env,
  tables : Tables,
  key : String,
) -> Bytes? raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Takes away the large objects nothing points at any more. Of each it asks again whether that is
/// so, deletes it in the store, and only then its row here: cut off in between, it is done again,
/// which does no harm.
pub async fn blob_round(
  env : @run.Env,
  tables : Tables,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  raise Broken("not written yet")
}
