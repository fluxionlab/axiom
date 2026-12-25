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
  let names = program.settings.map(s => s.name)
  told_apart("setting", names, settings.keys().collect())
  told_apart("digest key", program.digest_keys, digest_keys.keys().collect())
  let all : Map[String, @plan.Value] = Map([])
  let missing = []
  for s in program.settings {
    match (settings.get(s.name), s.starts) {
      (Some(v), _) | (None, Some(v)) => all[s.name] = v
      (None, None) => missing.push("setting \{s.name}")
    }
  }
  for k in program.digest_keys {
    match digest_keys.get(k) {
      None => missing.push("digest key \{k}")
      Some(bytes) =>
        if bytes.length() == 0 {
          missing.push("digest key \{k}, which is empty")
        }
    }
  }
  guard missing is [] else { raise Broken("not given: \{missing.join(", ")}") }
  {
    cap,
    driver,
    program,
    clock,
    blobs,
    settings: all,
    digest_keys: digest_keys.copy(),
    in_test,
    probe: None,
  }
}

///|
fn told_apart(
  what : String,
  declared : Array[String],
  given : Array[String],
) -> Unit raise Stop {
  let more = given.filter(name => !declared.contains(name))
  guard more is [] else { raise Broken("no such \{what}: \{more.join(", ")}") }
}

///|
/// The digest of a text with the key of this name. The keys themselves cannot be read.
pub fn Env::digest(
  self : Env,
  key : String,
  text : String,
) -> String raise Stop {
  guard self.digest_keys.get(key) is Some(bytes) else {
    raise Broken("there is no digest key \{key}")
  }
  @digest.hmac_sha256_hex(bytes, text)
}

///|
/// Where a test stands beside a dispatch.
pub(all) struct Probe {
  /// Called at each of these points; the dispatch waits until it returns.
  at : async (Point) -> Unit
  /// This lock is left out. `Held` then does not have it either.
  leaves_out : (Lock) -> Bool
  /// The check that every row written is held is left out, to see what the lock was for.
  unchecked : Bool
}

///|
/// One thing a dispatch takes, for a test to leave out.
#derive(Eq, Debug)
pub(all) enum Lock {
  /// The row, as far as it is held for this reason.
  Row(@plan.RowKey, @plan.Why)
  Door(@plan.RowKey)
  /// By its name.
  Key(String)
}

///|
#derive(Eq, Debug)
pub(all) enum Point {
  BeforeDoor(@plan.RowKey)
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
