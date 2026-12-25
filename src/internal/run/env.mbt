///|
/// Where large objects are kept.
pub(open) trait BlobStore {
  async fn put(Self, String, Bytes) -> Unit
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
  /// Milliseconds. The one clock: the moment of a dispatch, due dates, leases and credentials all go
  /// by it, and none by that of the database.
  clock : () -> Int64
  /// The id of a new row, event or request: 128 random bits, never counted on from what is there, so
  /// that none is given twice. Only `trial` puts another in its place.
  new_id : () -> String
  blobs : &BlobStore?
  settings : Map[String, @plan.Value]
  priv digest_keys : Map[String, Bytes]
  /// The database is one for tests, and stamped so. What only warns in service stops a test.
  in_test : Bool
  /// Only `trial` sets it, and an application never sees an `Env`.
  probe : Probe?
}

///|
/// Raises when a setting or a key that was declared is not given, or one that was not is, or a column
/// or a payload has large objects and there is nowhere to keep them.
pub fn Env::new(
  cap : @kernel.Cap,
  driver : &@driver.DatabaseDriver,
  program : @plan.Program,
  clock~ : () -> Int64,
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
    match settings.get(s.name) {
      // The one that was given can still be changed by whoever gave it.
      Some(v) => all[s.name] = v.copy()
      None => missing.push("setting \{s.name}")
    }
  }
  if blobs is None && keeps_blobs(program) is Some(at) {
    missing.push("where large objects are kept (blobs=), as in \{at}")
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
    new_id: @random.id,
    blobs,
    settings: all,
    digest_keys: digest_keys.copy(),
    in_test,
    probe: None,
  }
}

///|
/// The first place that takes a large object.
fn keeps_blobs(program : @plan.Program) -> String? {
  let takes = (ty : @plan.TypePlan) => {
    let mut found = false
    ty.walk(t => found = found || t is Blob)
    found
  }
  for e in program.entities {
    for c in e.columns {
      if takes(c.ty) {
        return Some("\{e.name}.\{c.name}")
      }
    }
  }
  for a in program.asks {
    for i in a.items {
      if takes(i.ty) {
        return Some("\{a.name}.\{i.name}")
      }
    }
  }
  for p in program.processes {
    for i in p.receipt {
      if takes(i.ty) {
        return Some("\{p.name}.\{i.name}")
      }
    }
  }
  None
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
  /// Called at each of these points; the dispatch waits until it returns. Where it raises `Again`,
  /// this attempt is given up and the next begins, as after a deadlock.
  at : async (Point) -> Unit
  /// This place is left out of what is locked, and `Held` does not have it either. A row that
  /// another place asks for too is still held, as strongly as that one asks.
  leaves_out : (@plan.Spot) -> Bool
  /// Both checks are left out: that every row written is held, and that no row is read after the
  /// locks that is not. With either of them left on, a lock taken away would always end in `Broken`
  /// and never show what it was for.
  unchecked : Bool
}

///|
#derive(Eq, Debug)
pub(all) enum Point {
  /// The decision has been tried: the snapshot it was tried in is closed, and the transaction that
  /// writes has not begun. Only on PostgreSQL, where an interaction has guarded reads, and not in a
  /// transaction of the application.
  Rehearsed
  BeforeDoor(@plan.RowKey)
  AfterDoor(@plan.RowKey)
  BeforeKey(String, Array[@plan.Spot])
  AfterKey(String, Array[@plan.Spot])
  BeforeRow(@plan.RowKey, @plan.Strength, Array[@plan.Spot])
  AfterRow(@plan.RowKey, @plan.Strength, Array[@plan.Spot])
  /// All is held and read again; the decision comes next.
  Held
  /// The moment was taken, each time it is.
  Now(Int64)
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

///|
/// Test support, and only that: new rows get their ids from here.
pub fn Env::numbered(self : Env, new_id : () -> String) -> Env raise Stop {
  if !self.in_test {
    raise Broken("only an application opened for a test can be given its ids")
  }
  { ..self, new_id, }
}
