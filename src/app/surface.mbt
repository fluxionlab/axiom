// What an application is handed and what it hands over. What it calls is in `calls.mbt`.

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
fn Store::dialect(self : Store) -> @driver.Dialect {
  match self.at {
    Postgres(_, _) => Postgres
    Sqlite(_) => Sqlite
  }
}

///|
async fn Store::driver(
  self : Store,
) -> &@driver.DatabaseDriver raise @driver.DriverError {
  match self.at {
    Postgres(url, max_connections) => {
      let driver : &@driver.DatabaseDriver = @driver.PostgresDriver::open(
        url,
        max_connections~,
      )
      driver
    }
    Sqlite(path) => {
      let driver : &@driver.DatabaseDriver = @driver.SqliteDriver::open(path)
      driver
    }
  }
}

///|
/// Something to be done after each dispatch that has changed something.
pub struct PostCommit {
  priv name : String
  priv run : async (@model.Dispatched) -> Unit
}

///|
/// It is told which dispatch it was, and `Dispatched::changes` reads what that has done from the record.
/// What it raises is put down for somebody to look at and changes
/// nothing; where the process ends before it has run it is not made up for. What has to happen is a
/// `process`.
pub fn post_commit(
  name : String,
  run : async (@model.Dispatched) -> Unit,
) -> PostCommit {
  { name, run, }
}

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
/// Something is wrong with the declarations, with what the application was asked for or with the
/// framework, and it shows only now. Nothing was done, unless it says that this is not known. It is not
/// for whoever called, and somebody has to look at it.
#derive(Debug)
pub suberror Broken {
  Broken(String)
}

///|
/// What came of a dispatch.
pub struct Done[S] {
  result : S
  /// It was done before, and this is the answer of that time.
  replayed : Bool
  /// It has written something.
  changed : Bool
  priv cap : @kernel.Cap
  priv born : Array[@plan.RowKey]
  priv given : (@plan.RowKey, @plan.Cells)?
  priv versions : Map[@plan.RowKey, Int32]
}

///|
/// The ids of the rows of this entity it has made, in the order they were made in. What is in them is
/// asked for by a query.
pub fn[S, E] Done::born(
  self : Done[S],
  entity : @model.Entity[E],
) -> Array[@model.Id[E]] {
  let name = entity.plan(self.cap).name
  self.born.filter(r => r.entity == name).map(r => @model.Id::parse(r.id))
}

///|
/// Which version this row is now, so that he can go on without asking for it again. It is told of a row this
/// dispatch has made, and of one of which he said which version he had looked at. Of any other it is None,
/// also where the dispatch has written it: somebody else may have done so since he looked, and nobody has
/// compared. It is None too of a row that is gone, and where this was done before (`replayed`). Then ask by
/// a query.
pub fn[S, E] Done::version(
  self : Done[S],
  entity : @model.Entity[E],
  id : @model.Id[E],
) -> @model.Version[E]? {
  let id = id.text(self.cap)
  self.versions
  .get({ entity: entity.plan(self.cap).name, id, })
  .map(version => @model.Version::parse(@plan.version_text(id, version)))
}

///|
/// What a key that `replays` hands back in this column, by its `gives_back`. None where only the id of
/// the row may be told: he does not see it, or something was written.
pub fn[S, E, T, K] Done::given(
  self : Done[S],
  column : @model.Field[E, T, K],
) -> T? raise @model.BadValue {
  let (entity, name) = column.place(self.cap)
  guard self.given is Some((row, cells)) &&
    row.entity == entity &&
    cells.get(name) is Some(value) else {
    return None
  }
  Some(column.taken(value, self.cap))
}

///|
/// Where the next page starts. It can be given to whoever asks and taken back as text: it is made sure
/// of when it is used, and tells nothing he was not told.
#derive(Eq, Debug)
pub struct Cursor {
  text : String
}

///|
pub fn Cursor::parse(text : String) -> Cursor {
  { text, }
}

///|
pub struct Page[Q] {
  rows : Array[@model.Got[Q]]
  /// None where this was the last.
  next : Cursor?
}

///|
/// The content of a large object, or why there is none.
#derive(Eq, Debug)
pub(all) enum Content {
  Bytes(Bytes)
  /// There is no such row, or he does not see it.
  NoRow
  /// Nothing was put there.
  NoContent
  /// He sees the row and not this column.
  Hidden
  Erased
}

///|
/// Something from outside, or something due, that came to nothing and waits for somebody.
#derive(Eq, Debug)
pub struct Leftover {
  id : String
  /// The interaction, the process or the timer.
  at : String
  /// The entity and the id of the row it is about.
  row : (String, String)?
  since : @model.Time
  why : String
  /// The items of it that are personal data of whom nobody can tell. Nothing was done with it, so no row
  /// says whose they are, and erasing somebody does not reach them: look whether it is about him.
  /// `close_leftover` takes them away.
  personal : Array[String]
}

///|
/// Several things done in one transaction, or none of them.
pub struct Tx[U] {
  priv app : App
  priv run : @engine.Run
  priv by : @model.By[U]
}
