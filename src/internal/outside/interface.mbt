///|
/// What another system tells: a report, or the answer to a request.
pub(all) enum Told {
  Reported(interaction~ : String, by~ : @plan.ByPlan, cells~ : @plan.Cells)
  /// `key` as it was sent. An `Accepted` changes nothing but when it is asked again. One that says
  /// the opposite of the answer before it is dispatched as `against` that one.
  Answered(process~ : String, by~ : @plan.ByPlan, key~ : String, @code.Reply)
}

///|
/// By which the other side knows a request: the process and the row, and nothing else. No two are
/// spelled alike, whatever the names.
pub fn request_key(process : String, host : @plan.RowKey) -> String {
  "\{process.length()}.\{process}.\{host.entity.length()}.\{host.entity}.\{host.id}"
}

///|
/// What becomes of it. It is kept from the moment this is returned, whichever it is.
#derive(Debug)
pub(all) enum Heard {
  Done(@run.Outcome)
  Refused(@plan.RefusalPlan)
  /// Something received earlier is not done yet, or this one has failed and will be tried again.
  Waiting
}

///|
/// Keeps it in a transaction of its own, under the shared lock of the inbox and with the time taken
/// after that; then does what was received before it and is not concluded; then this one, by
/// `@engine.dispatch`. `Broken` only when it could not be kept.
pub async fn receive(
  engine : @engine.Engine,
  told : Told,
) -> Heard raise @run.Stop {
  desk_of(engine).receive(told)
}

///|
/// Whoever works through what is due, received and to be sent. Its name is that of its leases.
pub struct Worker {
  engine : @engine.Engine
  name : String
  priv sender : Sender
  /// How often what was received has failed in this process, and when last.
  priv failed : Counts
}

///|
/// `Broken` when a process has no handler or a handler no process, and when one looks up although
/// the process never does, or the other way round.
pub fn Worker::new(
  engine : @engine.Engine,
  name~ : String,
  handlers : Array[@code.Handler],
) -> Worker raise @run.Stop {
  {
    engine,
    name,
    sender: Sender::new(
      { ..desk_of(engine), line: Some(Line::new()), },
      name,
      handlers,
      longest=50_000,
    ),
    failed: Counts::new(),
  }
}

///|
/// Does what was received and is not concluded, the earliest first.
pub async fn Worker::received_round(
  self : Worker,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  self.sender.desk.received_round(self.failed, halt)
}

///|
/// Does the timers whose moment has come, the earliest first, each after what was received up to
/// that moment.
pub async fn Worker::due_round(
  self : Worker,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  self.sender.desk.due_round(self.failed, halt)
}

///|
/// Leases requests and sends them, or looks up those whose fate is unknown. The answer goes through
/// `receive`. A lease that has run out is taken over by whoever comes first, so there is no round
/// of its own for that.
pub async fn Worker::deliver_round(
  self : Worker,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  self.sender.deliver_round(halt)
}

///|
/// Gives back the leases on what has not been sent yet, so that nobody waits for them to run out.
/// What has been sent keeps its lease: nobody can know what became of it.
pub async fn Worker::give_back(self : Worker) -> Int32 raise @run.Stop {
  self.sender.give_back()
}

///|
/// All of these at once, and the large objects nothing points at any more, until `halt` is asked.
/// Then each finishes the one thing it is at, what was taken and not sent is given back, and it
/// returns; that takes as long as a handler may take, 50 seconds. `Outdated` when another version of
/// the application has taken the database over.
pub async fn Worker::run(
  self : Worker,
  halt : @run.Halt,
) -> Unit raise @run.Stop {
  let { engine, sender, failed, .. } = self
  let loops : Loops = {
    desk: sender.desk,
    sender,
    counts: failed,
    blobs: halt => @land.blob_round(engine.env, engine.tables, halt),
    idle: Idle,
  }
  loops.run(halt)
}

///|
/// One thing that came to nothing.
#derive(Eq, Debug)
pub(all) struct Leftover {
  id : String
  at : String
  row : @plan.RowKey?
  since : Int64
  why : String
  /// The items of it that are personal data of whom nobody can tell: it was not done, so no row has
  /// them. Whoever is erased, they stay here until it is done or closed.
  of_nobody : Array[String]
}

///|
pub async fn leftovers(
  engine : @engine.Engine,
  by~ : @plan.ByPlan,
) -> Array[Leftover] raise @run.Stop {
  desk_of(engine).leftovers(by)
}

///|
pub async fn try_again(
  engine : @engine.Engine,
  by~ : @plan.ByPlan,
  id : String,
) -> Heard raise @run.Stop {
  desk_of(engine).try_again(by, id)
}

///|
pub async fn close(
  engine : @engine.Engine,
  by~ : @plan.ByPlan,
  id : String,
  why~ : String,
) -> Unit raise @run.Stop {
  desk_of(engine).close(by, id, why)
}
