///|
/// What another system tells: a report, or the answer to a request.
#derive(Eq, Debug)
pub(all) enum Told {
  Reported(interaction~ : String, by~ : @plan.ByPlan, cells~ : @plan.Cells)
  Answered(process~ : String, host~ : @plan.RowKey, @run.Answer)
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
  raise Broken("not written yet")
}

///|
/// The other side of a process, given by the application when it opens.
pub(open) trait Channel {
  /// `key` is the same at every attempt for one request.
  async fn send(Self, key~ : String, @plan.Cells) -> Reply
  async fn look_up(Self, key~ : String) -> Reply
}

///|
#derive(Eq, Debug)
pub(all) enum Reply {
  Completed(@plan.Cells)
  Failed(code~ : String, message~ : String)
  /// It has it; the answer comes later through `receive`, or by looking it up.
  Accepted
  /// It has never heard of the key.
  Unknown
}

///|
/// The channels by the names of the processes. One worker holds leases under one name.
pub struct Worker {
  engine : @engine.Engine
  name : String
  priv channels : Map[String, &Channel]
  priv failed : Map[String, Int32]
}

///|
/// `Broken` when a process has no channel or a channel no process.
pub fn Worker::new(
  engine : @engine.Engine,
  name~ : String,
  channels : Map[String, &Channel],
) -> Worker raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Does what was received and is not concluded, the earliest first.
pub async fn Worker::received_round(
  self : Worker,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Does the timers whose moment has come, the earliest first, each after what was received up to
/// that moment.
pub async fn Worker::due_round(
  self : Worker,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Leases requests and sends them, or looks up those whose fate is unknown. The answer goes through
/// `receive`. A lease that has run out is taken over by whoever comes first, so there is no round
/// of its own for that.
pub async fn Worker::deliver_round(
  self : Worker,
  halt : @run.Halt,
) -> @run.Round raise @run.Stop {
  raise Broken("not written yet")
}

///|
/// Gives back the leases on what has not been sent yet, so that nobody waits for them to run out.
/// What has been sent keeps its lease: nobody can know what became of it.
pub async fn Worker::give_back(self : Worker) -> Int32 raise @run.Stop {
  raise Broken("not written yet")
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
}

///|
pub async fn leftovers(
  engine : @engine.Engine,
  by~ : @plan.ByPlan,
) -> Array[Leftover] raise @run.Stop {
  raise Broken("not written yet")
}

///|
pub async fn try_again(
  engine : @engine.Engine,
  by~ : @plan.ByPlan,
  id : String,
) -> Heard raise @run.Stop {
  raise Broken("not written yet")
}

///|
pub async fn close(
  engine : @engine.Engine,
  by~ : @plan.ByPlan,
  id : String,
  why~ : String,
) -> Unit raise @run.Stop {
  raise Broken("not written yet")
}
