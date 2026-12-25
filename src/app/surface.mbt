// What an application calls once it is open. No type of a package under `internal/` is told here but
// by a name of this one. Still to come, as they need words `model` does not have yet: `dispatch`,
// `answered`, `ask`, `wait`, `content`, `post_commit`, the settings and handlers, and the arguments
// of `App::open` that go with them.

///|
/// Which database, and how it is reached.
pub struct Store {
  priv at : StoreAt
}

///|
priv enum StoreAt {
  Postgres(String, Int32)
  Sqlite(String)
}

///|
pub fn postgres(url : String, max_connections~ : Int32 = 10) -> Store {
  { at: Postgres(url, max_connections), }
}

///|
/// The path of the file, or `:memory:`.
pub fn sqlite(path : String) -> Store {
  { at: Sqlite(path), }
}

///|
pub using @run {trait BlobStore}

///|
/// Tells the loops to come to an end.
pub struct Halt {
  priv halt : @run.Halt
}

///|
pub fn Halt::new() -> Halt {
  { halt: @run.Halt::new(), }
}

///|
/// Each finishes what it has in hand and takes up nothing more.
pub fn Halt::ask(self : Halt) -> Unit {
  self.halt.ask()
}

///|
/// Several things done in one transaction, or none of them.
pub struct Tx[U] {
  priv run : @engine.Run
  priv by : @model.By[U]
}

///|
/// Runs `f`, from its start again when the database asks for that, and commits what it has done.
/// Whatever is refused or fails in it undoes all of it, also where `f` catches the error.
pub async fn[U, T] App::transaction(
  self : App,
  by~ : @model.By[U],
  within~ : @model.Span,
  f : async (Tx[U]) -> T,
) -> T {
  raise @run.Broken("not written yet")
}

///|
/// Hands in a large object. Only he can put it into a payload.
pub async fn[U] App::put(
  self : App,
  by~ : @model.By[U],
  body : Bytes,
  media_type~ : String,
) -> @model.Blob {
  raise @run.Broken("not written yet")
}

///|
/// Does what falls due, what was received and what is to be sent, and takes large objects away,
/// until `halt` is asked; then gives back the leases on what was not sent and returns. Nothing of
/// this happens unless some process runs it. `name` tells the leases of one process from those of
/// another.
pub async fn App::run_loops(
  self : App,
  name~ : String,
  halt~ : Halt,
) -> Unit raise Rejected {
  raise Rejected([
    { check: "run", at: "App::run_loops", what: "not written yet", },
  ])
}
