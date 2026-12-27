///|
/// An application open for a test. Keys, large objects and the other side of every process are made
/// up in memory.
pub struct Trial {
  priv app : @app.App
  priv door : @model.Door
  priv cap : @kernel.Cap
  priv engine : @engine.Engine
  priv now : Ref[Int64]
  /// Does what falls due, what was received and what is to be sent, when it is told to.
  priv worker : @outside.Worker
  /// One delivery after the other, however they are begun: whoever comes second finds nothing left to be
  /// taken, and the first may not have sent it yet.
  priv sending : @async.Mutex
  /// What the other side has had, each attempt once.
  priv had : Array[Sent]
}

///|
/// What the other side of a process was sent about one row.
pub struct Sent {
  process : String
  /// The id of the row.
  row : String
  /// The same at every attempt.
  key : String
  content : Json
}

///|
/// What lies under it, for a test that has to look at the engine itself.
pub fn Trial::under(self : Trial) -> @engine.Engine {
  self.engine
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
/// Large objects in memory.
priv struct Shelf {
  there : Map[String, Bytes]
}

///|
impl @app.BlobStore for Shelf with fn put(self, key, body) {
  self.there[key] = body
}

///|
impl @app.BlobStore for Shelf with fn get(self, key) {
  self.there.get(key)
}

///|
impl @app.BlobStore for Shelf with fn delete(self, key) {
  self.there.remove(key)
}

///|
/// Opens it on an empty database and stamps that as one for tests: `App::open` refuses it from then
/// on, and this refuses any that is not empty. `numbered`: ids are given in the order the rows are made
/// in, so that the same test makes the same rows twice. `both_ways`: whatever nothing says the order of
/// is done the other way round as well, within the same dispatch, and has to come to the same; and what
/// hangs on the rows of a dispatch is asked and worked out once more when it is over, all of it. A test
/// that is only about time or about many at once can do without.
pub async fn Trial::open(
  modules : Array[@model.Module],
  store~ : @app.Store,
  starts_at~ : @model.Time,
  settings~ : Array[@model.SetTo] = [],
  numbered~ : Bool = false,
  both_ways~ : Bool = true,
) -> Trial raise @app.Rejected {
  Trial::open_as(
    modules,
    @kernel.Cap::mint(),
    store~,
    starts_at~,
    settings~,
    numbered~,
    both_ways~,
  )
}

///|
/// The same for a test of the framework itself. Only a package of the framework can ask.
pub async fn Trial::open_as(
  modules : Array[@model.Module],
  cap : @kernel.Cap,
  store~ : @app.Store,
  starts_at~ : @model.Time,
  settings~ : Array[@model.SetTo] = [],
  numbered~ : Bool = false,
  both_ways~ : Bool = true,
) -> Trial raise @app.Rejected {
  let now = Ref(starts_at.ms())
  let had : Array[Sent] = []
  let last = Ref(0)
  let new_id = () => {
    last.val += 1
    last.val.to_string().pad_start(12, '0')
  }
  let (app, door) = @app.App::open_as(
    modules,
    cap,
    store~,
    settings~,
    post_commit=[],
    blobs=holds => {
      guard holds else { return None }
      let shelf : Shelf = { there: Map([]), }
      Some(shelf)
    },
    digest_keys=names => {
      // Not secret: whoever reads a test reads it.
      Map::from_iter(
        names
        .iter()
        .map(name => (name, @utf8.encode("the key \{name} of a test"))),
      )
    },
    clock=() => now.val,
    take_back=false,
    in_test=true,
    both_ways~,
    new_id?=if numbered { Some(new_id) } else { None },
  )
  let engine = app.engine(cap)
  let worker = @outside.Worker::new(
    engine,
    name="trial",
    engine.env.program.processes.map(p => the_other_side(p, had)),
  ) catch {
    stop => {
      app.close() catch {
        _ => ()
      }
      raise @app.rejected_by(stop, cap)
    }
  }
  { app, door, cap, engine, now, worker, sending: @async.Mutex(), had, }
}

///|
/// It has what it was sent, and what comes of it is told by `Trial::answers`.
#warnings("-unused_async")
fn the_other_side(
  process : @plan.ProcessPlan,
  had : Array[Sent],
) -> @code.Handler {
  let about = @outside.request_key(process.name, {
    entity: process.entity,
    id: "",
  })

  {
    process: process.name,
    send: async fn(sending) {
      had.push({
        process: process.name,
        row: sending.key.replace(old=about, new=""),
        key: sending.key,
        content: sending.content,
      })
      Accepted
    },
    look_up: match process.look_up {
      Every(_) => Some(async fn(_) { Accepted })
      Never(_) => None
    },
  }
}

///|
fn Trial::broken(self : Trial, why : String) -> Error {
  @app.public_of(@run.Stop::Broken(why), self.cap)
}

///|
/// Gives the connections back.
pub async fn Trial::close(self : Trial) -> Unit {
  self.app.close()
}

///|
/// One column of a row that is put there.
pub struct Holds[E] {
  priv column : String
  priv value : Result[@plan.Value, String]
}

///|
/// Any column that is stored, those the kernel stamps too.
#warnings("-unused_trait_bound")
pub fn[E, T, K : @model.Stored] holds(
  column : @model.Field[E, T, K],
  value : T,
) -> Holds[E] {
  let (column, value) = column.holding(value, @kernel.Cap::mint())
  { column, value, }
}

///|
/// Puts one row there, in whatever state. No rule, no request and no record of a look comes of it.
/// Its types, references, keys and checks are made sure of, and computed columns are worked out:
/// what a test starts from has to be something that could be. What a state asks of whoever comes into
/// it is not asked: it held then, and need not hold any more.
pub async fn[E] Trial::seed(
  self : Trial,
  entity : @model.Entity[E],
  cells : Array[Holds[E]],
) -> @model.Id[E] {
  let name = entity.plan(self.cap).name
  let all : @plan.Cells = Map([])
  for cell in cells {
    let at = "\{name}.\{cell.column}"
    if all.contains(cell.column) {
      raise self.broken("\{at} is given twice")
    }
    match cell.value {
      Ok(value) => all[cell.column] = value
      Err(wanted) => raise self.broken("\{at} is not \{wanted}")
    }
  }
  let id = (self.engine.env.new_id)()
  @engine.seed(self.engine, { entity: name, id, }, all) catch {
    error => raise @app.public_of(error, self.cap)
  }
  @model.Id::parse(id)
}

///|
/// Puts the clock forward, from one moment at which something is to be done to the next, and does all
/// that was received, falls due or is to be sent on the way.
pub async fn Trial::pass(self : Trial, by : @model.Span) -> Unit {
  guard by.ms() >= 0L else { raise self.broken("the clock does not go back") }
  let end = self.now.val + by.ms()
  for ;; {
    match self.told_of_errors(() => self.all_that_is_due()) {
      Some(at) if at > self.now.val && at <= end => self.now.val = at
      _ if self.now.val < end => self.now.val = end
      _ => return
    }
  }
}

///|
/// What comes in from outside and what falls due is done by the worker, and it goes on where one of these
/// ends with an error: that is put down for somebody to look at. A test is told at once.
async fn[T] Trial::told_of_errors(self : Trial, f : async () -> T) -> T {
  let before = self.engine.broke().length()
  let done = f()
  if self.engine.broke()[before:] is [why, ..] {
    raise self.broken(why)
  }
  done
}

///|
/// Does all there is to do at this moment, and tells when there is something again.
async fn Trial::all_that_is_due(self : Trial) -> Int64? {
  let halt = @run.Halt::new()
  for ;; {
    let rounds = [
      self.worker.received_round(halt),
      self.worker.due_round(halt),
      self.deliver_round(halt),
    ] catch {
      error => raise @app.public_of(error, self.cap)
    }
    if rounds.iter().any(r => r.did > 0 || r.more) {
      continue
    }
    let mut next : Int64? = None
    for round in rounds {
      if round.next_at is Some(at) &&
        at > self.now.val &&
        (next is None || (next is Some(other) && at < other)) {
        next = Some(at)
      }
    }
    return next
  }
}

///|
async fn Trial::deliver_round(
  self : Trial,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  self.sending.acquire()
  defer self.sending.release()
  self.worker.deliver_round(halt)
}

///|
/// The other side has all that is on its way to it: nobody answers what he was not sent. What falls due
/// is not done here, only by `pass`.
async fn Trial::delivered(self : Trial) -> Unit {
  let halt = @run.Halt::new()
  for ;; {
    let round = self.deliver_round(halt) catch {
      error => raise @app.public_of(error, self.cap)
    }
    if round.did == 0 && !round.more {
      return
    }
  }
}

///|
/// The other side tells what came of what it was sent for this row.
pub async fn[E, P] Trial::answers(
  self : Trial,
  process : @model.Process[E, P],
  id : @model.Id[E],
  reply : @model.Reply[P],
) -> Unit {
  self.delivered()
  self.told_of_errors(() => {
    self.app.answered(
      process,
      by=self.door.system("the other side"),
      key=@outside.request_key(process.name, self.host(process, id)),
      reply,
    )
  })
}

///|
/// The other side is never heard of: it is as if every attempt had been made and nobody knew what
/// became of any of them.
pub async fn[E, P] Trial::goes_silent(
  self : Trial,
  process : @model.Process[E, P],
  id : @model.Id[E],
) -> Unit {
  self.delivered()
  let host = self.host(process, id)
  let outcome = @engine.dispatch(
    self.engine,
    Answered(received=None, process=process.name, host~, against=None, Unknown),
  ) catch {
    error => raise @app.public_of(error, self.cap)
  }
  if outcome.nowhere {
    raise self.broken(
      "\{process.name} is not waiting for an answer about \{host.entity} \{host.id}",
    )
  }
}

///|
fn[E, P] Trial::host(
  self : Trial,
  process : @model.Process[E, P],
  id : @model.Id[E],
) -> @plan.RowKey {
  { entity: process.plan(self.cap).entity, id: id.text(self.cap), }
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
#warnings("-unused_async")
pub async fn Trial::loose_ends(self : Trial) -> LooseEnds {
  let (payload, unlocked) = self.engine.loose_ends()
  { payload, unlocked, }
}

///|
/// Everything the other side has been sent up to now, in the order it came.
pub async fn Trial::sent(self : Trial) -> Array[Sent] {
  self.delivered()
  self.had.copy()
}

///|
/// The rows there are, whoever may see them, by their ids.
pub async fn[E] Trial::rows(
  self : Trial,
  of : @model.Entity[E],
) -> Array[@model.Row[E]] {
  self.found(of, "", [])
}

///|
pub async fn[E] Trial::row(
  self : Trial,
  of : @model.Entity[E],
  id : @model.Id[E],
) -> @model.Row[E]? {
  let rows = self.found(of, " WHERE t.\"id\" = \{self.one()}", [
    Text(id.text(self.cap)),
  ])
  rows.get(0)
}

///|
/// The version of a row by its number: a row is born as 1, and each dispatch that changes it makes one
/// more. An application is handed the version by a query or a dispatch; an example also has to name one
/// that is over, or one that is not there yet.
pub fn[E] Trial::version(
  self : Trial,
  id : @model.Id[E],
  number : Int32,
) -> @model.Version[E] {
  @model.Version::parse("\{number}.\{id.text(self.cap)}")
}

///|
/// What the layers of every dispatch up to now have met: what was put one after the other, what was
/// reached already, and who went by what was while another changed it.
pub fn Trial::layer_notes(self : Trial) -> Array[String] {
  self.engine.layer_notes()
}

///|
/// What something received said, as it was put down; "" where nothing was.
pub async fn Trial::said(self : Trial, id : String) -> String {
  let rows = self.engine.env.driver.query(
    "SELECT \"cells\" FROM \{@names.kernel_table(Received)} WHERE \"id\" = \{self.one()}",
    [Text(id)],
  ) catch {
    error => raise @app.public_of(error, self.cap)
  }
  if rows is [row, ..] && row.get_at(0) is Some(Text(said)) {
    said
  } else {
    ""
  }
}

///|
fn Trial::one(self : Trial) -> String {
  self.engine.tables.parameter(Text(0, 0), 1)
}

///|
async fn[E] Trial::found(
  self : Trial,
  of : @model.Entity[E],
  narrowed : String,
  values : Array[@driver.SqlValue],
) -> Array[@model.Row[E]] {
  let name = of.plan(self.cap).name
  let tables = self.engine.tables
  let rows = self.engine.env.driver
    .query(
      "SELECT \{tables.columns(name, "t")} FROM \{@names.table(name)} t\{narrowed}",
      values,
    )
    .map(row => tables.read(name, row)) catch {
      error => raise @app.public_of(error, self.cap)
    }
  rows.sort_by((a, b) => if a.key.before(b.key) { -1 } else { 1 })
  rows.map(row => of.row(row, self.cap))
}
