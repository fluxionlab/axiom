///|
/// Deterministic interleaving harness.
///
/// Each concurrent transaction runs as an `Actor` task. Actor code calls `Actor::at(point)` at
/// named yield points; it only proceeds past a point when the orchestrator has told it to run
/// further. Lock waits are never guessed by sleeping: the orchestrator asks PostgreSQL through a
/// separate monitor connection (`pg_blocking_pids`) and waits for the observable blocked state.
priv struct Actor {
  name : String
  cmds : @async.Queue[String]
  reports : @async.Queue[String]
  mut target : String
  mut pid : Int64
  trace : Array[String]
  /// Schedules with more than two transactions: a transaction that was rolled back by a
  /// retryable conflict reports it and waits for the orchestrator before it starts again.
  mut park_on_retry : Bool
  /// Schedules with more than two transactions: a decision that is run again in place (after a
  /// fenced read turned out stale under the lock) also passes the yield point 'decided'.
  mut yield_on_rerun : Bool
}

///|
fn Actor::new(name : String, trace : Array[String]) -> Actor {
  {
    name,
    cmds: @async.Queue::Queue(kind=@aqueue.Kind::Unbounded),
    reports: @async.Queue::Queue(kind=@aqueue.Kind::Unbounded),
    target: "",
    pid: 0L,
    trace,
    park_on_retry: false,
    yield_on_rerun: false,
  }
}

///|
/// Called by actor code once before doing anything: waits for the first command.
async fn Actor::arm(self : Actor) -> Unit {
  self.target = self.cmds.get()
}

///|
/// Yield point. Records the point in the shared trace and parks if it is the current target.
async fn Actor::at(self : Actor, point : String) -> Unit {
  self.trace.push("\{self.name} @ \{point}")
  if self.target == point {
    self.reports.put(point)
    self.target = self.cmds.get()
  }
}

///|
/// Called before every attempt after the first. With `park_on_retry` the actor holds no lock
/// here; the orchestrator lets every other released transaction settle before it lets this one
/// begin again, so the order of the retry does not depend on timing.
async fn Actor::retry_gate(self : Actor) -> Unit {
  if self.park_on_retry {
    self.pid = 0L
    self.reports.put("retry")
    let _ = self.cmds.get()
  }
}

///|
fn Actor::note(self : Actor, text : String) -> Unit {
  self.trace.push("\{self.name} : \{text}")
}

///|
/// Called by actor code when its body has finished (committed, aborted or failed).
async fn Actor::finish(self : Actor, summary : String) -> Unit {
  self.trace.push("\{self.name} = \{summary}")
  self.reports.put("end")
}

///|
priv suberror HarnessError {
  HarnessError(String)
}

///|
async fn backend_pid(tx : &@driver.TransactionConn) -> Int64 {
  let rows = tx.query("SELECT pg_backend_pid()::bigint AS pid", [])
  match rows[0].get("pid") {
    Some(v) => v.as_int().unwrap_or(0L)
    None => 0L
  }
}

///|
async fn show_isolation(tx : &@driver.TransactionConn) -> String {
  let rows = tx.query("SHOW transaction_isolation", [])
  match rows[0].get_at(0) {
    Some(v) => v.as_text().unwrap_or("?")
    None => "?"
  }
}
