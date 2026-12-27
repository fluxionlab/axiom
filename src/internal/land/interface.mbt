///|
/// The tables of one application in one kind of database: how each column is kept, bound and read.
pub struct Tables {
  priv program : @plan.Program
  priv dialect : @driver.Dialect
  priv tables : Array[Table]
  priv hidden : @plan.Hidden
}

///|
pub fn Tables::new(
  program : @plan.Program,
  dialect : @driver.Dialect,
) -> Tables {
  { program, dialect, tables: tables_of(program), hidden: program.hidden(), }
}

///|
/// Makes what is missing in an empty database, and makes sure of one that is not: it belongs to
/// this engine; every table that is used, the kernel's too, is in `current_schema()` and not merely
/// found along the `search_path`; its columns, keys, references and indexes are those declared; and
/// the digest keys are those it was worked on with before, as with another the same request would not
/// be known again and be done twice; and it is stamped as a database for tests exactly when `env.in_test`, where only an empty one will do.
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
  let keys : Map[String, Json] = Map([])
  for name in self.program.digest_keys {
    keys[name] = Json::string(env.digest(name, "which key this is"))
  }
  self.open_in(env.cap, env.driver, take_back, for_tests=env.in_test, keys~)
}

///|
/// The first thing in every transaction that dispatches: a shared lock on the fingerprint, and in a
/// statement of its own whether it is still ours. If not, `Outdated`. Keeping what was received
/// does not ask it.
pub async fn Tables::still_current(
  self : Tables,
  env : @run.Env,
  tx : &@driver.TransactionConn,
  locked~ : Bool = false,
) -> Unit raise @run.Stop {
  ignore(env)
  self.current_in(tx, locked~)
}

///|
/// The lock that `still_current` takes on PostgreSQL, for whoever takes it in a statement that he needs
/// anyway, before the one that asks: he says `locked=true`.
pub let current_lock : String = "pg_advisory_xact_lock_shared(1635279214, (SELECT oid FROM pg_namespace WHERE nspname = current_schema())::int)"

///|
/// What stands between `SELECT` and `FROM` for a whole row, each column with `alias.` before it.
/// Derived columns that are kept are among them; a `Lookup` is not.
pub fn Tables::columns(
  self : Tables,
  entity : String,
  alias_ : String,
) -> String {
  guard self.tables.iter().find_first(t => t.name == entity) is Some(t) else {
    abort("there is no entity \{entity}")
  }
  let out = [@names.column("id")]
  for c in t.columns {
    out.push(@names.column(c.name))
    if c.has_mark() {
      out.push(@names.erased_mark(c.name))
    }
  }
  out.push(@names.own(Version))
  out.push(@names.own(LastEvent))
  out.map(c => "\{alias_}.\{c}").join(", ")
}

///|
/// The row that `columns` has brought. What does not fit its type is `Broken`.
pub fn Tables::read(
  self : Tables,
  entity : String,
  row : @driver.SqlRow,
) -> @plan.Stored raise @run.Stop {
  self.table(entity).stored(row)
}

///|
/// A value as a parameter. A decimal goes as the integer it is without its point, and is kept so:
/// both databases then compare, order and add it up exactly, and nothing has to be cast.
pub fn Tables::bind(
  self : Tables,
  ty : @plan.TypePlan,
  value : @plan.Value,
) -> @driver.SqlValue raise @run.Stop {
  ignore(self)
  match value {
    Null if ty.nullable() => Null
    Gone if ty.personal() => Null
    Null | Gone => raise Broken("no value where there has to be one")
    _ =>
      to_sql(ty, value) catch {
        Unfit => raise Broken("a value that is not of its type")
      }
  }
}

///|
/// How the parameter with this number stands in a statement: `$3::bigint`, or `?3`. The number
/// counts from 1, and may stand more than once and in any order. PostgreSQL is told the type, as it cannot always see it.
pub fn Tables::parameter(
  self : Tables,
  ty : @plan.TypePlan,
  number : Int32,
) -> String {
  match self.dialect {
    Postgres => "\{self.dialect.placeholder(number)}::\{cast_type(ty)}"
    // A bare `?` would go by where it stands.
    Sqlite => "?\{number}"
  }
}

///|
/// One value from a column of a row. Where a value has to be there and none is, it has been erased.
/// Of a column with a mark none is told as `Null` here: whoever has to know asks the mark, or `read`.
pub fn Tables::value(
  self : Tables,
  ty : @plan.TypePlan,
  value : @driver.SqlValue,
) -> @plan.Value raise @run.Stop {
  ignore(self)
  match value {
    Null if ty.nullable() => Null
    Null if ty.personal() => Gone
    Null => raise Broken("no value where there has to be one")
    _ =>
      from_sql(ty, value) catch {
        Unfit => raise Broken("a value that is not of its type")
      }
  }
}

///|
/// Whether the column has `@names.erased_mark` beside it: personal data that may be absent.
pub fn Tables::has_mark(
  self : Tables,
  entity : String,
  column : String,
) -> Bool {
  self.tables
  .iter()
  .any(t => {
    t.name == entity &&
    t.columns.iter().any(c => c.name == column && c.has_mark())
  })
}

///|
/// The condition under which the key at this place holds of a row: it has not put its key aside, and
/// is in one of the states of the key. Whoever looks a row up by the key writes it into the
/// statement as it is given, or PostgreSQL does not use the index.
pub fn Tables::key_holds(
  self : Tables,
  entity : String,
  key : Int32,
  alias_ : String,
) -> String raise @run.Stop {
  guard self.tables.iter().find_first(t => t.name == entity) is Some(t) &&
    t.keys.get(key) is Some(plan) else {
    raise Broken("there is no key \{key} of \{entity}")
  }
  key_holds(plan, "\{alias_}.")
}

///|
/// The rows for which this timer has not gone off for the moment that is there now, as the index of
/// the timer has it: the moment is there, it has not gone off for it, and the row is in one of the
/// states `while_` names. Whether all of `while_` holds is still to be asked. Whoever looks for what
/// is due writes it as it is given, or the index is not used.
pub fn Tables::waits(
  self : Tables,
  timer : String,
  alias_ : String,
) -> String raise @run.Stop {
  for t in self.tables {
    for one in t.timers {
      if one.name == timer {
        return one.waits("\{alias_}.")
      }
    }
  }
  raise Broken("there is no timer \{timer}")
}

///|
/// Which declaration a violation is of. The names are made here, so they are only taken apart here.
/// The text of the database is not in it, as that may have a value in it.
pub fn Tables::stop_of(self : Tables, error : @driver.DriverError) -> @run.Stop {
  stop_for(self, error)
}

///|
/// Which rule did it, and which of its arms; the decision is `decide`. For the log and for errors.
#derive(Eq, Debug)
pub(all) struct Origin {
  rule : String
  arm : Int32
}

///|
/// Who did what to one row: which rules put it there or took it away, and which rules each of its
/// columns has become something else by, in the order in which they did. Of a new row the columns count
/// from its birth on.
pub(all) struct Origins {
  row : Array[Origin]
  cells : Map[String, Array[Origin]]
}

///|
/// What becomes of one row, everything put together: its own columns, the derived ones, those that
/// are erased. `was` and `now` are whole rows. A column that is the same in both is not written.
/// Neither the version nor the event is told: `land` writes both.
pub(all) enum Write {
  Born(@plan.RowKey, now~ : @plan.Cells, by~ : Origins)
  /// `adds`: of the columns that are counts and sums, by how much; written as `c = c + ?`. `now` has
  /// what they come to.
  Changed(
    @plan.RowKey,
    was~ : @plan.Cells,
    now~ : @plan.Cells,
    adds~ : @plan.Cells,
    by~ : Origins,
  )
  Removed(@plan.RowKey, was~ : @plan.Cells, by~ : Origins)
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
  /// What the rows that are born had in the first moment. A rule may have changed them since: the
  /// record tells both, and the same thing told again is held against the first.
  births : Map[@plan.RowKey, @plan.Cells]
  /// Of what was received only the owner is still to be filled in, and what is not here is dropped.
  personal : Array[PersonalItem]
  requests : Array[Request]
  concludes : (String, Conclusion)?
  /// Whose the personal data in them are: what `of_the_erased` has told.
  whose : Whose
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
///
/// `standing`: the version and the last event of rows that were read under their lock; of the others it
/// asks. Where rows may not overlap, those with the same values are done one after the other; that is held
/// here if it is not yet. `last`: the transaction commits next, and the commit looks at the references.
pub async fn land(
  env : @run.Env,
  tables : Tables,
  landing : Landing,
  standing~ : Map[@plan.RowKey, (Int64, String)] = Map([]),
  last~ : Bool = false,
) -> Landed raise @run.Stop {
  let held = landing.held
  let wanted = @hold.Wanted::new()
  if tables.wants_apart(landing.writes, wanted) {
    @hold.take(env, held, wanted)
  }
  let done = tables.land_in(
    held.tx(),
    landing,
    { row: k => held.row(k), key: name => held.key(name), },
    env.probe is Some(probe) && probe.unchecked,
    known=standing,
    last~,
    there=k => held.row(k) is Some(_),
  )
  for w in landing.writes {
    if w is Born(row, ..) {
      held.born(row)
    }
  }
  done
}

///|
/// What was received, has personal data in it, and nobody has found out whose: it was refused, does
/// not agree with another, or is not done yet. By its id the items. Whoever says that somebody is erased
/// says these, too, for one of them may be about him. It is empty once each is done or closed.
pub async fn of_nobody_yet(
  tx : &@driver.TransactionConn,
  tables : Tables,
) -> Map[String, Array[String]] raise @run.Stop {
  { tables, tx, }.of_nobody_yet()
}

///|
/// The rows with something of one of them, and which of their columns are cleared: found along the
/// references of `held_by`, read without a lock. Whoever erases locks them, asks again, and puts
/// `Gone` into the columns.
pub async fn rows_of(
  tx : &@driver.TransactionConn,
  tables : Tables,
  owners : Array[Owner],
) -> Array[(@plan.RowKey, Array[String])] raise @run.Stop {
  { tables, tx, }.rows_of(owners)
}

///|
/// Whose the personal data are that these writes would put down, and of each row the columns with something of
/// one who has been erased, in this dispatch, as `erased` says, or before. Whoever puts the dispatch together
/// makes them `Gone`, and with them all that is worked out from them, before he lands it. He holds all rows it
/// goes by, so that nobody is erased from then on until the commit. `told`: what has been told of the same
/// dispatch under the locks it holds now; that is not asked again.
pub async fn of_the_erased(
  tx : &@driver.TransactionConn,
  tables : Tables,
  writes : Array[Write],
  erased : Array[Owner],
  told~ : Whose = Whose::nobody(),
) -> (Whose, Map[@plan.RowKey, Array[String]]) raise @run.Stop {
  { tables, tx, }.of_the_erased(writes, erased, told)
}

///|
/// Finds out at once what `of_the_erased` will ask for each of these, the states one dispatch goes through, and
/// puts it into `told`. Whoever goes through them one after the other gives it that.
pub async fn tell_ahead(
  tx : &@driver.TransactionConn,
  tables : Tables,
  states : Array[Array[Write]],
  told : Whose,
) -> Unit raise @run.Stop {
  { tables, tx, }.tell_ahead(states, told)
}

///|
/// Whether he has been erased: nothing of his may be written any more. Asked under the lock on him.
pub async fn is_erased(
  tx : &@driver.TransactionConn,
  tables : Tables,
  owner : Owner,
) -> Bool raise @run.Stop {
  { tables, tx, }.erased(owner)
}

///|
/// A group of rows that are counted: the entity, the column with the number, and what the rows of the group
/// have in common.
pub(all) struct Count {
  entity : String
  column : String
  within : @plan.Cells
}

///|
/// Draws the next `many[i]` numbers of each group, and tells the first of them. No group is named twice. Each
/// has a count of its own that only goes up, so a number is never given twice, not even that of a row that
/// was removed. The parent is held with `Change`, so that nobody waits here for another out of turn; the rows
/// of the counts themselves are locked in any case, always in the same order.
pub async fn draw_numbers(
  held : @hold.Held,
  tables : Tables,
  of : Array[Count],
  many : Array[Int32],
) -> Array[Int64] raise @run.Stop {
  { tables, tx: held.tx(), }.draw_numbers(of, many)
}

///|
/// From now on the counts of these groups go on after `last[i]`: for a group nobody else can know of, or of
/// which this transaction has drawn more than it has given.
pub async fn count_from(
  held : @hold.Held,
  tables : Tables,
  of : Array[Count],
  last : Array[Int64],
) -> Unit raise @run.Stop {
  { tables, tx: held.tx(), }.count_from(of, last)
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
  { tables, tx, }.past_event("once_key", once_key)
}

///|
/// What somebody is told who asks for the same once more: of the event only that.
pub(all) struct PastAnswer {
  event : String
  result : (@plan.RowKey, String?)?
  born : Array[@plan.RowKey]
  payload_digest : String?
}

///|
/// The columns of `PastAnswer`, for whoever asks for it in a statement that he sends anyway and that has
/// `_Event_` in it by this name.
pub fn answer_columns(alias_ : String) -> Array[String] {
  ["id", "result_entity", "result_id", "result_state", "payload_digest", "born"].map(name => {
      "\{alias_}.\"\{name}\""
    },
  )
}

///|
/// Reads them from the place `from` on. None where there is no such event.
pub fn answer_in(
  row : @driver.SqlRow,
  from : Int32,
) -> PastAnswer? raise @run.Stop {
  guard maybe_in(row.get_at(from)) is Some(event) else { return None }
  Some({
    event,
    result: match row_in(row.get_at(from + 1), row.get_at(from + 2)) {
      Some(host) => Some((host, maybe_in(row.get_at(from + 3))))
      None => None
    },
    born: layers_in(json_in(row.get_at(from + 5))).map(o => @plan.RowKey::{
      entity: o.kind,
      id: o.id,
    }),
    payload_digest: maybe_in(row.get_at(from + 4)),
  })
}

///|
/// The same by itself, by the key it was asked for with.
pub async fn answer_by_once(
  tx : &@driver.TransactionConn,
  tables : Tables,
  once_key : String,
) -> PastAnswer? raise @run.Stop {
  { tables, tx, }.past_answer("once_key", once_key)
}

///|
/// The event by which something received was done. By then nothing personal in it may be left that
/// would tell it by its content.
pub async fn answer_of_received(
  tx : &@driver.TransactionConn,
  tables : Tables,
  id : String,
) -> PastAnswer? raise @run.Stop {
  { tables, tx, }.past_answer("received", id)
}

///|
/// Something received, as it is kept before anything is done about it.
pub(all) struct Received {
  id : String
  cause : @plan.RootKey
  host : @plan.RowKey?
  /// By which the other system knows it; unique together with the cause.
  their_key : String?
  /// By the clock of whoever took it. Which of those with one key came first it does not tell.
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
/// Keeps it. Whether the content is the same is asked without the columns that `OncePlan` says are
/// the letter's own, and of personal data only as far as they are still kept: a digest of them would
/// give them away after they are erased. Of two at once only one is `New`.
///
/// What is told by one key is numbered in the order in which it is put down, whatever the clocks say. `alone`:
/// whoever calls has the lock of `key_told_lock`.
pub async fn keep(
  tx : &@driver.TransactionConn,
  tables : Tables,
  received : Received,
  alone~ : Bool = false,
) -> Kept raise @run.Stop {
  { tables, tx, }.keep(received, alone~)
}

///|
/// The lock under which all that is told by one key is put down one after the other, for whoever takes it on
/// PostgreSQL in a statement that he needs anyway: he says `alone=true`. The parameters are the first two.
pub fn key_told_lock(
  cause : @plan.RootKey,
  their_key : String,
) -> (String, Array[@driver.SqlValue]) {
  (
    "pg_advisory_xact_lock(hashtextextended(current_schema() || ' ' || length($1::text) || ' ' || $1::text || ' ' || $2::text, 0))",
    [Text(cause_words(cause).1), Text(their_key)],
  )
}

///|
/// What was received, for doing it: the personal data put back.
pub async fn received(
  tx : &@driver.TransactionConn,
  tables : Tables,
  id : String,
) -> Received? raise @run.Stop {
  { tables, tx, }.received(id)
}

///|
/// The same of several at once, by their ids; one that is not there is not among them.
pub async fn received_all(
  tx : &@driver.TransactionConn,
  tables : Tables,
  ids : Array[String],
) -> Map[String, Received] raise @run.Stop {
  { tables, tx, }.received_all(ids)
}

///|
/// Concludes it without a dispatch having done it: refused, given up, differing, closed. One that
/// was done is concluded by `land`. When it is `Done`, its secrets go, and the personal data of which nobody
/// knows whose they are; when it is given up or `Closed`, all of them. After the others they stay, as somebody
/// may still have it done. One that was given up and is told again has those of the new telling.
pub async fn conclude(
  tx : &@driver.TransactionConn,
  tables : Tables,
  id : String,
  conclusion : Conclusion,
  at~ : Int64,
) -> Unit raise @run.Stop {
  let writer : Writer = { tables, tx, }
  writer.concluded(id, conclusion, at)
  // What is done in a dispatch has none left.
  if conclusion is Done {
    writer.without_secrets(id)
  }
}

///|
/// Whose the personal data are that were put down as nobody's: by a version that was replaced, which cannot tell, or
/// before he was there. What is of somebody who has been erased since goes. `told`: whose the items of an answer are.
/// Before it is concluded and stays.
pub async fn whose_now(
  tx : &@driver.TransactionConn,
  tables : Tables,
  received : Received,
  told : Map[String, Array[Owner]],
) -> Unit raise @run.Stop {
  { tables, tx, }.whose_now(received, told)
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
/// Nor does one that `Differs`: nothing was done by it.
/// Only one that is `Done` is something the next can say the opposite of; when it is not, somebody
/// has to see to it first.
pub async fn standing(
  tx : &@driver.TransactionConn,
  tables : Tables,
  process~ : String,
  host~ : @plan.RowKey,
  before~ : String,
) -> Standing? raise @run.Stop {
  { tables, tx, }.standing_answer(process, host, before)
}

///|
/// What a dispatch has done, read from the record of it: the rows by their entity and id, the cells by
/// their name. A row of an entity of which no record is kept is not among them.
pub async fn changes_of(
  env : @run.Env,
  tables : Tables,
  event : String,
) -> Array[@code.ToldChange] raise @run.Stop {
  tables.changes_of(env.driver, event)
}

///|
/// For which moment this timer has gone off last for the row. Asked again under the lock.
pub async fn fired_at(
  tx : &@driver.TransactionConn,
  tables : Tables,
  timer~ : String,
  row~ : @plan.RowKey,
) -> Int64? raise @run.Stop {
  { tables, tx, }.fired_at(timer, row)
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
  { tables, tx, }.note(trouble, at, None)
}

///|
/// Those that are open, of this kind.
pub async fn troubles(
  tx : &@driver.TransactionConn,
  tables : Tables,
  kind : String,
) -> Array[Trouble] raise @run.Stop {
  { tables, tx, }.troubles(kind)
}

///|
/// It is no trouble any more.
pub async fn settle(
  tx : &@driver.TransactionConn,
  tables : Tables,
  trouble : Trouble,
  why~ : String?,
  at~ : Int64,
) -> Unit raise @run.Stop {
  { tables, tx, }.settle(trouble, why, at)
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
  tables.put_blob(
    { cap: env.cap, driver: env.driver, blobs: env.blobs, clock: env.clock, },
    env.new_id,
    by,
    media,
    body,
  )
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
  { tables, tx, }.blobs_are_his(by, keys)
}

///|
/// The content, or none from the moment it is to be taken away.
pub async fn blob_body(
  env : @run.Env,
  tables : Tables,
  key : String,
) -> Bytes? raise @run.Stop {
  tables.blob_body(
    { cap: env.cap, driver: env.driver, blobs: env.blobs, clock: env.clock, },
    key,
  )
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
  tables.blob_round(
    { cap: env.cap, driver: env.driver, blobs: env.blobs, clock: env.clock, },
    halt,
  )
}

///|
/// The items of something received that meant something else when it was put down, or are not declared
/// any more, or have to be there now: 1.50 was kept as 150, and is not to be read as that. It is
/// empty when all can be read, and then `received` tells what was received.
pub async fn told_otherwise(
  tx : &@driver.TransactionConn,
  tables : Tables,
  id : String,
) -> Array[String] raise @run.Stop {
  { tables, tx, }.told_otherwise(id)
}

///|
/// The same of one that has been read: from the texts in its columns `cause`, `name` and `shape`.
pub fn Tables::received_otherwise(
  self : Tables,
  cause : String,
  name : String,
  shape : String,
) -> Array[String] raise @run.Stop {
  shaped_otherwise(
    json_in(Some(Text(shape))),
    self.items(cause_in(Some(Text(cause)), Some(Text(name)))),
  )
}

///|
/// The same of a request, from the text in its column `shape`.
pub fn Tables::request_otherwise(
  self : Tables,
  process : String,
  shape : String,
) -> Array[String] raise @run.Stop {
  shaped_otherwise(json_in(Some(Text(shape))), self.sent_items(process))
}

///|
/// Whether this is read at each attempt, and so has no place in a request.
pub fn Tables::read_anew(self : Tables, one : @plan.SentPlan) -> Bool {
  self.hidden.read_anew(one)
}

///|
/// Whether something in it was taken out of personal data. Unlike that, it has a value when he is erased.
pub fn Tables::takes_out(self : Tables, value : @plan.Ast) -> Bool {
  self.hidden.takes_out(value)
}

///|
/// Whether any of these, who are all of this kind, was erased at this moment or later. Where nothing tells
/// when it was, he was.
pub async fn any_erased_since(
  tx : &@driver.TransactionConn,
  tables : Tables,
  kind : String,
  ids : Array[String],
  since : Int64,
) -> Bool raise @run.Stop {
  let writer : Writer = { tables, tx, }
  for part in writer.parts(ids, 3) {
    let found = writer.query(
      "SELECT 1 FROM \{@names.kernel_table(Erasing)} g LEFT JOIN \{@names.kernel_table(Event)} e ON e.\"id\" = g.\"event\" WHERE g.\"who\" = \{writer.word(1)} AND g.\"id\" IN (\{part.0}) AND (e.\"done_at\" IS NULL OR e.\"done_at\" >= \{tables.parameter(Int, 2)}) LIMIT 1",
      [Text(kind), Int(since), ..part.1],
    )
    if !found.is_empty() {
      return true
    }
  }
  false
}

///|
/// What a request has kept of what is to be sent.
pub fn Tables::request_content(
  _self : Tables,
  content : String,
) -> @plan.Cells raise @run.Stop {
  unkept_cells(json_in(Some(Text(content))))
}

///|
/// Whether it is the same thing told again, where a key that `replays` finds a row that is there: the row as
/// it was born, against the one the same moment would bring now. What the kernel gives by itself is another
/// each time and is left out.
pub fn Tables::same_row(
  self : Tables,
  name : String,
  old~ : @plan.Cells,
  new~ : @plan.Cells,
) -> Bool raise @run.Stop {
  guard self.program.entities.iter().find_first(e => e.name == name)
    is Some(entity) else {
    raise Broken("there is no entity \{name}")
  }
  let numbered = match self.program.limits_of(name) {
    Some(limits) => limits.sequences.map(s => s.0)
    None => []
  }
  for c in entity.columns {
    if c.how is (Caller(_) | Derived) || numbered.contains(c.name) {
      continue
    }
    guard (old.get(c.name), new.get(c.name)) is (Some(was), Some(now)) else {
      raise Broken("\{name} comes without its column \{c.name}")
    }
    if !same(c.ty, was, now) {
      return false
    }
  }
  true
}
