///|
/// The one clock of the application. Rules, queries, due dates and leases all go by it.
pub(open) trait Clock {
  /// Milliseconds.
  fn now(Self) -> Int64
  /// Returns when that long has passed on this clock, or earlier. Whoever waits looks again.
  async fn sleep(Self, Int64) -> Unit
}

///|
/// Where large objects are kept.
pub(open) trait BlobStore {
  async fn put(Self, key~ : String, media~ : String, Bytes) -> Unit
  async fn get(Self, String) -> Bytes?
  /// Taking away what is not there is no error.
  async fn delete(Self, String) -> Unit
}

///|
/// What an application was opened with. It is handed on as an argument; nothing of it is global.
pub struct Env {
  cap : @kernel.Cap
  driver : &@driver.DatabaseDriver
  program : @plan.Program
  clock : &Clock
  blobs : &BlobStore?
  settings : Map[String, @plan.Value]
  priv digest_keys : Map[String, Bytes]
  /// What only warns in service stops a test.
  in_test : Bool
  /// Only `trial` sets it, and an application never sees an `Env`.
  probe : Probe?
}

///|
/// Raises when a setting or a key that was declared is not given, or one that was not is.
pub fn Env::new(
  cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  program : @plan.Program,
  clock~ : &Clock,
  blobs~ : &BlobStore?,
  settings~ : Map[String, @plan.Value],
  digest_keys~ : Map[String, Bytes],
  in_test~ : Bool,
) -> Env raise Stop {
  raise Broken("not written yet")
}

///|
/// The digest of a text with the key of this name. The keys themselves cannot be read.
pub fn Env::digest(
  self : Env,
  key : String,
  text : String,
) -> String raise Stop {
  raise Broken("not written yet")
}

///|
/// Where a test stands beside a dispatch.
pub(all) struct Probe {
  /// Called at each of these points; the dispatch waits until it returns.
  at : async (Point) -> Unit
  /// This lock is left out. `Held` then does not have it either.
  leaves_out : (@plan.Why) -> Bool
  /// The check that every row written is held is left out, to see what the lock was for.
  unchecked : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum Point {
  BeforeDoor(@plan.RowKey)
  AfterDoor(@plan.RowKey)
  BeforeKey(String)
  BeforeRow(@plan.RowKey, @plan.Strength, Array[@plan.Why])
  AfterRow(@plan.RowKey, @plan.Strength, Array[@plan.Why])
  AfterKey(String)
  /// All is held and read again; the decision comes next.
  Held
  BeforeLanding
  AfterLanding
  BeforeCommit
  AfterCommit
  /// It begins again, for this reason.
  Again(String)
}

///|
/// Test support, and only that: the same with somebody standing beside it. `Broken` where the
/// application was not opened for a test.
pub fn Env::probed(self : Env, probe : Probe) -> Env raise Stop {
  if !self.in_test {
    raise Broken("only an application opened for a test can be probed")
  }
  { ..self, probe: Some(probe), }
}
