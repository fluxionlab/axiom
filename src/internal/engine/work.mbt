///|
/// One try at one dispatch. A new one is made whenever it begins again.
priv struct Work {
  run : Run
  root : @plan.RootPlan
  by : @plan.ByPlan?
  /// The id of the event, which is that of the payload for the rules.
  event : String
  /// What it all starts from: the payload, or the row the answer or the timer is about.
  start : At
  answer : @plan.Cells
  received : Int64
  store : Store
  /// The rows that came with their lock: they stay as they are.
  locked : Map[@plan.RowKey, @plan.Stored]
  /// The rows a decision has asked for, by the number of the read; and the anchors of its sets.
  read : Map[(Int32, Bool), Map[String, Unit]]
  /// Of a set it has asked for with a condition, the rows that goes by more than themselves for, whether they
  /// are in it or not.
  chosen : Map[Int32, Map[String, Unit]]
  /// It is asked whether this row is in a set. Whoever changes what stands in it holds the anchor of the set, and
  /// that is held: only what it goes by of others has to be.
  mut choosing : @plan.RowKey?
  settings : @plan.Cells
  /// The one moment of the dispatch, once all is held.
  mut now : Int64?
  /// Somebody has gone by it.
  mut now_used : Bool
  /// How much was held when it was taken.
  mut now_with : Int32
  /// All that was foreseen is held and read again: from here on whatever is asked has to be held.
  mut settled : Bool
  /// In a test: which line of the plan has told of which row, so far.
  told_of : Map[(@plan.RowKey, @plan.Spot), Unit]
  /// What is asked just now is no ground for anything.
  mut quiet : Int32
  /// Where it is only tried: what it would hold. Nothing is locked then, and nothing landed.
  dry : @hold.Wanted?
  queue : Array[Happened]
  entered : Array[Entered]
  /// The rows it has put there, and those that were there already where it would have.
  made : Shared[@plan.RowKey, Made]
  come_upon : Array[@plan.RowKey]
  origins : Map[@plan.RowKey, @land.Origins]
  /// The sets gone through: the rule, and the row they belong to.
  swept : Array[(String, String)]
  /// The rules of what it starts from.
  mut first_steps : Array[@plan.StepPlan]
  /// The layer that is being done, and within it the one that this is the work of.
  mut layer : Int32
  call : Call?
  ledger : Ledger
  /// What the decision has handed over. When all is done once more it is not run again.
  mut handed_over : (Array[@code.Given], Array[(String, String)])?
  /// What it decides by, and how many ids there were before it did.
  mut asked : Asked?
  mut decided_from : Int32
  /// Done in layers: what this one call has done, to be put together with what the others have.
  ops : Array[Op]?
  /// The states this dispatch has brought a row into.
  reached : Shared[
    (@plan.RowKey, String, String),
    Array[Array[@plan.EffectPlan]],
  ]
  /// It would bring the row where this dispatch has brought it already.
  mut met : Bool
  mut host : @plan.RowKey?
  /// So many of `entered` have been asked what their state asks for.
  mut gated : Int32
  /// The layers in which something was asked of who comes into a state or into a set.
  passed : Array[Passed]
  /// Whose the rows are that a decision hands over, and who of them was erased before: only while those are put
  /// there, and only where one of them comes in behind a door that is shut.
  mut told_of_new : @land.Whose?
  /// How rows were born that are there already where one would have been made.
  old_births : Map[@plan.RowKey, @land.Birth]
  /// When that was received which has put them there, of those where that matters.
  old_received : Map[@plan.RowKey, Int64]
  /// What `whose` told each named row to hang on, by the item that names it.
  tied : Map[String, Array[@plan.RowKey]]
  /// The rows foretold to be born, whoever makes them: a set may have them in it by the time its turn
  /// comes, and what they point at has to be held.
  coming : Array[Foretold]
  /// Which of them has this name, and which is born with this: the entity and the cells, spelled out.
  coming_as : Map[String, Int32]
  coming_with : ByValue
  /// By which rules, one after the other, rows are made there out of new ones of the same layer, and so many each.
  coming_by : Map[String, Int32]
  /// There was more to foretell than is foretold. So of any rule something may be left to hold when its turn comes.
  mut cut_short : Bool
  /// Where it is asked in the turn of a rule what will be: its layer and its name. What comes before it is done.
  since : (Int32, String)?
  /// How many rules can make rows in each layer, one for each of its causes.
  makers : Map[Int32, Int32]
  /// What is foretold to be written into the rows that are there.
  turning : Map[@plan.RowKey, Turnings]
  turning_as : ByValue
  /// How much has been foretold.
  mut told : Int32
  /// Only in a test, see `asks_anew`: the cells the decision has gone by, by their rows; the rows of its sets, by the
  /// number of the set, and since when, where not from the beginning; and the cells of the row that is being written that
  /// become what they do whatever they were.
  went_by : Map[@plan.RowKey, Array[String]]
  came_in : Map[(Int32, String), Int32?]
  anyway : Map[Place, Unit]
}

///|
/// A row that is foretold to be born.
priv struct Foretold {
  /// What stands for its id as long as it has none. No row in the database has such a one.
  name : String
  entity : String
  cells : @plan.Cells
  /// The first layer in which it is.
  mut layer : Int32
  /// Who makes it in that layer.
  makers : Array[Maker]
  /// Which of them there is already: by the rule, and by the entity and the id of what has caused it.
  made_by : Map[(String, String, String), Array[Int32]]
  /// So many rows had to be made in that layer, one after the other, for this one to be made.
  mut nth : Int32
  /// The rules by which it comes to be made in that layer, the first one first.
  mut by : String
  turning : Turnings
}

///|
/// A rule and what has caused it. In a layer each has its turn once.
priv struct Maker {
  rule : String
  cause : At
}

///|
/// Something that has happened, and may cause rules.
priv struct Happened {
  node : Int32
  kind : Kind
  /// None for the payload.
  row : @plan.RowKey?
  /// The row as it was right then.
  cells : @plan.Cells
}

///|
priv enum Kind {
  Start
  Birth
  Enters(String, String)
}

///|
/// A row has come into a state. What the state asks for is asked when the layer is done.
priv struct Entered {
  row : @plan.RowKey
  column : String
  state : String
  /// The transition that has brought it there; empty where it was born so.
  arm : Array[@plan.EffectPlan]
}

///|
/// More has to be held than was known when the locks were taken, or what was read before one of them
/// was given is out of date. It begins again, with that known.
priv suberror Anew {
  Anew(String)
}

///|
fn Work::program(self : Work) -> @plan.Program {
  self.run.engine.env.program
}

///|
fn Work::tx(self : Work) -> &@driver.TransactionConn {
  self.run.held.tx()
}

///|
/// Asks, and reads what is missing for the answer until there is one.
async fn[T] Work::ask(self : Work, f : () -> T raise @eval.Short) -> T {
  for ;; {
    let done = Some(f()) catch {
      NotRead(_, _) => None
      Wrong(why) => raise @run.Stop::Broken(why)
    }
    if done is Some(done) {
      return done
    }
    guard !self.store.lacks.is_empty() else {
      raise @run.Stop::Broken(
        "something could not be read, and nobody can say what",
      )
    }
    self.store.fetch(self.tx())
  }
}

///|
/// Asks the same of all of these, only to have read what it takes: what is missing for any of them is read
/// for all at once. Whoever asks then finds it, and what cannot be told is told in its turn. Of a single one it is
/// read as it asks, unless `even_one`: that one may be about many rows, or what is found out by it is needed.
async fn[A] Work::read_ahead(
  self : Work,
  all : Array[A],
  f : (A) -> Unit raise @eval.Short,
  even_one~ : Bool = false,
) -> Unit {
  guard all.length() > (if even_one { 0 } else { 1 }) else { return }
  for ;; {
    for one in all {
      self.quietly(() => f(one)) catch {
        _ => ()
      }
    }
    guard !self.store.lacks.is_empty() else { return }
    self.store.fetch(self.tx())
  }
}

///|
/// What `f` tells of each, once all that it asks is read: for all of them at once. Of those it cannot tell anything of
/// there is nothing.
async fn[A, B] Work::told_ahead(
  self : Work,
  all : Array[A],
  f : (A) -> Array[B] raise @eval.Short,
) -> Array[B] {
  for ;; {
    let out = []
    for one in all {
      out.append(self.quietly(() => f(one))) catch {
        _ => ()
      }
    }
    guard !self.store.lacks.is_empty() else { return out }
    self.store.fetch(self.tx())
  }
}

///|
/// Without it counting as asked.
fn[T] Work::quietly(
  self : Work,
  f : () -> T raise @eval.Short,
) -> T raise @eval.Short {
  self.quiet += 1
  self.ledger.mute += 1
  defer {
    self.quiet -= 1
    self.ledger.mute -= 1
  }
  f()
}

///|
/// Somebody goes by what stands here. It has to be held, or another could change it before this commits;
/// what never changes need not be.
fn Work::look(self : Work, place : Place) -> Unit raise @eval.Short {
  guard self.makes_sure() else { return }
  let (row, varies, need) : (@plan.RowKey, Bool, @plan.Strength) = match place {
    There(row) =>
      (row, self.run.engine.index.can_go.contains(row.entity), KeyShare)
    // Whoever has no more than its key in hand lets others change the rest of it.
    Cell(row, column) => (row, self.varies(row.entity, column), Share)
    Key(_, _, _) | Next(_, _, _) => return
  }
  guard self.choosing != Some(row) else { return }
  if varies &&
    !self.made.contains(row) &&
    !(self.run.held.row(row) is Some(has) && has.at_least(need)) &&
    // One that is not there stays away: nobody can put a row there under its id. Where it stands for others
    // it is found by its key, which is held; and what is asked of it after all was made here.
    !(self.store.base.get(row) is Some(None)) {
    self.not_held(
      "a row of \{row.entity}",
      "\{place.text()} is asked for and the row is not held",
      wanted => wanted.row(row, need, NotForeseen),
    )
  }
}

///|
/// Somebody goes by which rows point at this one. Whoever adds one or takes one away has a share in it.
fn Work::look_among(
  self : Work,
  anchor : @plan.RowKey,
) -> Unit raise @eval.Short {
  guard self.makes_sure() && !self.made.contains(anchor) else { return }
  if !(self.run.held.row(anchor) is Some(has) && has.at_least(Change)) {
    self.not_held(
      "what points at a \{anchor.entity}",
      "what points at \{anchor.entity} \{anchor.id} is asked for and the row is not held",
      wanted => wanted.row(anchor, Change, NotForeseen),
    )
  }
}

///|
/// Somebody goes by who has this key, or by there being none. A key with a row in it which this dispatch
/// makes nobody else has.
fn Work::look_for_key(
  self : Work,
  at : Place,
  cells : @plan.Cells,
) -> Unit raise @eval.Short {
  guard self.makes_sure() && at is Key(entity, _, name) else { return }
  guard !self.run.held.key(name) && !self.leads_to_new(entity, cells) else {
    return
  }
  self.not_held(
    "a key of \{entity}",
    "\{at.text()} is asked for and the key is not held",
    wanted => wanted.key(name, NotForeseen),
  )
}

///|
fn Work::leads_to_new(
  self : Work,
  entity : String,
  cells : @plan.Cells,
) -> Bool {
  guard self.program().entity(entity) is Some(plan) else { return false }
  cells
  .iter()
  .any(cell => {
    cell.1 is Text(id) &&
    plan.column(cell.0) is Some(column) &&
    column.ty.points_to() is Some(to) &&
    self.made.contains({ entity: to, id, })
  })
}

///|
/// Whether what somebody goes by has to be held now. What this dispatch is told of the locks beforehand is
/// a foresight, and it is made sure of in service as in a test: what it misses would else be wrong now and
/// then, and nobody would know.
fn Work::makes_sure(self : Work) -> Bool {
  self.settled &&
  self.quiet == 0 &&
  self.dry is None &&
  !self.once_more() &&
  !(self.run.engine.env.probe is Some({ unchecked: true, .. }))
}

///|
/// It was not foreseen that this is needed, and so it is not held. That is an error of the kernel, and a
/// test stops with it. In service the dispatch goes on, to find whatever else is not held; but nothing that
/// it comes to counts: see `Work::nothing_lacks`. Then it begins again and holds all of that from the start,
/// in its place among the others, before anything is read. So it comes to the same as if it had been
/// foreseen.
fn Work::not_held(
  self : Work,
  what : String,
  why : String,
  wants : (@hold.Wanted) -> Unit,
) -> Unit raise @eval.Short {
  if self.run.engine.env.in_test {
    self.run.engine.tally.unlocked["\{what} is asked for and not held"] = ()
    raise Wrong(why)
  }
  wants(self.run.memory.known)
  if self.run.lacks is None {
    self.run.lacks = Some(why)
  }
}

///|
/// Raises where something was gone by that is not held. Whatever has come of the dispatch, be it an answer,
/// a refusal or an error, may then be wrong, and nobody is told of it; and nothing is written.
fn Run::nothing_lacks(self : Run) -> Unit raise Anew {
  if self.lacks is Some(why) {
    raise Anew(why)
  }
}

///|
/// It has all been done, under its locks, and is done once more to see whether it comes to the same.
fn Work::once_more(self : Work) -> Bool {
  !(self.ledger.round is First)
}

///|
/// Whether what stands in the column can become something else while the row is there.
fn Work::varies(self : Work, entity : String, column : String) -> Bool {
  guard self.program().entity(entity) is Some(plan) &&
    plan.column(column) is Some(c) else {
    return true
  }
  match c.how {
    Fixed | Link | Caller(_) | Sequence => c.ty.any_personal()
    Kept(_) | Mutable | State(_) | Derived => true
  }
}

///|
/// The moment of the dispatch. It is taken once all is held, and again when more was: somebody with
/// a later one may have been waited for. This is the only place that takes it.
async fn Work::take_now(self : Work) -> Unit {
  guard !self.once_more() else { return }
  let held = self.run.held.count()
  if self.now is Some(_) {
    guard held != self.now_with && self.tx().dialect() is Postgres else {
      return
    }
    // It goes on by the moment it has, to find whatever else is locked too late; but nothing of it counts.
    // Then all of that is held from the start, and it begins again once and not once for each.
    if self.now_used {
      self.now_with = held
      if self.run.lacks is None {
        self.run.lacks = Some(
          "something was locked after it had been asked what time it is",
        )
      }
      return
    }
  }
  let env = self.run.engine.env
  // It is done after it was received, whatever the clock says here: that of whoever took it may be ahead of
  // this one.
  let clock = (env.clock)()
  let now = if clock < self.received { self.received } else { clock }
  self.now = Some(now)
  self.now_with = held
  if self.dry is None {
    tell(env, Now(now))
  }
}

///|
/// The id of a new row. An attempt after another is given the ids that one was given, in the order
/// they were asked for.
fn Run::new_id(self : Run) -> String {
  let at = self.ids
  self.ids += 1
  if self.memory.ids.get(at) is Some(id) {
    return id
  }
  let id = (self.engine.env.new_id)()
  self.memory.ids.push(id)
  id
}

///|
/// The id of a new row that goes by this name. In one dispatch it is given the same one each time.
fn Run::id_for(self : Run, birth : String) -> String {
  if self.births.get(birth) is Some(id) {
    return id
  }
  let id = self.new_id()
  self.births[birth] = id
  id
}

///|
/// The id for the row that is born of this. Where the same comes about more than once, one after the
/// other, each has its own.
fn Work::id_for(self : Work, entity : String, birth : String) -> String {
  for n = 0; ; n = n + 1 {
    let id = self.run.id_for("\{birth} \{n}")
    if !self.made.contains({ entity, id, }) {
      break id
    }
  }
}

///|
/// A layer that is over: the rows as it found them and as it left them, what has come into a state in it, and
/// which rows it has written.
priv struct Passed {
  start : Touched
  now : Touched
  came : Array[Entered]
  touched : Array[@plan.RowKey]
}
