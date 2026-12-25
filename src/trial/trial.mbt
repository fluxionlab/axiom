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
/// on, and this refuses any that is not empty.
pub async fn Trial::open(
  modules : Array[@model.Module],
  store~ : @app.Store,
  starts_at~ : @model.Time,
  settings~ : Array[@model.SetTo] = [],
) -> Trial raise @app.Rejected {
  let cap = @kernel.Cap::mint()
  let now = Ref(starts_at.ms())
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
  )
  let engine = app.engine(cap)
  let worker = @outside.Worker::new(
    engine,
    name="trial",
    engine.env.program.processes.map(the_other_side),
  ) catch {
    stop => {
      app.close() catch {
        _ => ()
      }
      raise @app.rejected_by(stop, cap)
    }
  }
  { app, door, cap, engine, now, worker, }
}

///|
/// It has what it was sent, and what comes of it is told by `Trial::answers`.
#warnings("-unused_async")
fn the_other_side(process : @plan.ProcessPlan) -> @code.Handler {
  {
    process: process.name,
    send: async fn(_) { Accepted },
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
  /// Only marks whose column it is.
  priv of : Array[@model.Id[E]]
}

///|
/// Any column that is stored, those the kernel stamps too.
#warnings("-unused_trait_bound")
pub fn[E, T, K : @model.Stored] holds(
  column : @model.Field[E, T, K],
  value : T,
) -> Holds[E] {
  let (column, value) = column.holding(value, @kernel.Cap::mint())
  { column, value, of: [], }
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
    match self.all_that_is_due() {
      Some(at) if at > self.now.val && at <= end => self.now.val = at
      _ if self.now.val < end => self.now.val = end
      _ => return
    }
  }
}

///|
/// Does all there is to do at this moment, and tells when there is something again.
async fn Trial::all_that_is_due(self : Trial) -> Int64? {
  let halt = @run.Halt::new()
  for ;; {
    let rounds = [
      self.worker.received_round(halt),
      self.worker.due_round(halt),
      self.worker.deliver_round(halt),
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
/// The other side tells what came of what it was sent for this row.
pub async fn[E, P] Trial::answers(
  self : Trial,
  process : @model.Process[E, P],
  id : @model.Id[E],
  reply : @model.Reply[P],
) -> Unit {
  // Nobody answers what he was not sent.
  ignore(self.all_that_is_due())
  self.app.answered(
    process,
    by=self.door.system("the other side"),
    key=@outside.request_key(process.name, self.host(process, id)),
    reply,
  )
}

///|
/// The other side is never heard of: it is as if every attempt had been made and nobody knew what
/// became of any of them.
pub async fn[E, P] Trial::goes_silent(
  self : Trial,
  process : @model.Process[E, P],
  id : @model.Id[E],
) -> Unit {
  ignore(self.all_that_is_due())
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
