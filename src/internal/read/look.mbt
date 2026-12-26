// Asking a query: what can be told without the database, the one statement, and what comes back.

///|
/// He gives an argument that is for those only who see the column it asks for.
let filter_not_allowed : @plan.RefusalPlan = {
  code: "filter_not_allowed",
  status: 403,
}

///|
let cursor_expired : @plan.RefusalPlan = {
  code: "cursor_expired",
  status: 409,
}

///|
fn stale(query : @plan.QueryPlan) -> @run.Stop {
  Refused({ code: "stale_cursor", status: 409, }, at=query.name, about=None)
}

///|
/// A query and what it is asked with. Neither changes while it is under way, whatever the caller does
/// with what he has handed over.
priv struct Question {
  env : @run.Env
  tables : @land.Tables
  by : @plan.ByPlan
  query : @plan.QueryPlan
  args : @plan.Cells
  at_most : Int32
}

///|
/// The query is the one the application was opened with: what was made sure of when it was opened was
/// made sure of for that one.
fn Question::new(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  at_most~ : Int32 = query.at_most,
) -> Question raise @run.Stop {
  guard env.program.queries.iter().find_first(q => q.name == query.name)
    is Some(declared) &&
    (physical_equal(declared, query) || declared == query) else {
    raise Broken("\{query.name}: not a query this application was opened with")
  }
  if at_most < 1 || at_most > declared.at_most {
    raise Broken(
      "\{query.name}: it gives 1 to \{declared.at_most} rows at once",
    )
  }
  let args = kept_apart(args)
  check_args(declared, args)
  { env, tables, by, query: declared, args, at_most, }
}

///|
/// The same in a map of its own.
fn kept_apart(cells : @plan.Cells) -> @plan.Cells {
  fn copied(v : @plan.Value) -> @plan.Value {
    match v {
      Many(all) => Many(all.map(copied))
      One(cells) => One(kept_apart(cells))
      Floats(all) => Floats(all.copy())
      v => v
    }
  }

  let out : @plan.Cells = Map([])
  for name, value in cells {
    out[name] = copied(value)
  }
  out
}

///|
/// Every argument is given, and no other. One that may be left out is said to be.
fn check_args(
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> Unit raise @run.Stop {
  for arg in query.args {
    guard args.get(arg.name) is Some(value) else {
      raise Broken("\{query.name}: the argument \{arg.name} is not given")
    }
    if value is Null && !arg.ty.nullable() {
      raise Broken("\{query.name}: the argument \{arg.name} cannot be left out")
    }
  }
  for name in args.keys() {
    if !query.args.iter().any(a => a.name == name) {
      raise Broken("\{query.name}: it has no argument \{name}")
    }
  }
}

///|
/// A statement in the making, for him at this moment.
fn Question::print(self : Question, now : Int64) -> Print raise @run.Stop {
  greet(self.by, now, self.query.name)
  Print::new(
    self.env,
    self.tables,
    self.by,
    now,
    under=self.query.under,
    args=self.args,
  )
}

///|
/// The statement of a page as it is at this moment.
fn Question::prepared(
  self : Question,
  now : Int64,
  after~ : After?,
  until~ : @plan.Ast?,
) -> Statement raise @run.Stop {
  match self.print(now).page(self.query, self.at_most, after~, until~) {
    Some(statement) => statement
    None => raise Refused(nobody_for(self.by), at=self.query.name, about=None)
  }
}

///|
/// Whoever asks the database: a transaction, or the driver for one statement alone.
priv struct Asker(
  async (String, Array[@driver.SqlValue]) -> Array[@driver.SqlRow] raise @driver.DriverError,
)

///|
fn Asker::alone(driver : &@driver.DatabaseDriver) -> Asker {
  Asker((sql, binds) => driver.query(sql, binds))
}

///|
fn Asker::within(tx : &@driver.TransactionConn) -> Asker {
  Asker((sql, binds) => tx.query(sql, binds))
}

///|
/// The rows of one page, whether there are more, and what goes on record.
priv struct Looked {
  rows : Array[Row]
  more : Bool
  looks : Array[Look]
  /// Those of `looks` that he looked for a row by what he had already.
  asked_by : Array[Look]
}

///|
priv struct Row {
  seen : Seen
  /// It has come to what is waited for.
  ready : Bool
  /// What it is ordered by, and whether personal data in that had been erased.
  keys : Array[@driver.SqlValue]
  gone : Bool
}

///|
async fn Question::run(
  self : Question,
  statement : Statement,
  asker : Asker,
  now : Int64,
  after~ : After?,
) -> Looked raise @run.Stop {
  let query = self.query
  let (rows, first, applying) = self.judged(statement, asker)
  if after is Some(Row(_, gone~)) &&
    (place_of(first, "_from") == 0 || (yes(first, "_from_gone") && !gone)) {
    raise Refused(cursor_expired, at=query.name, about=None)
  }
  let looking = Looking::new(self.env, self.by, applying, query.name, now)
  let out = []
  let mut more = false
  for row in rows {
    // One row always comes, for who is calling; without a row of the query there is no id in it.
    guard row.get("_id") is Some(Text(id)) else { continue }
    if out.length() == self.at_most {
      more = true
      break
    }
    let row_key : @plan.RowKey = { entity: query.entity, id, }
    let seen = self.row(id, row)
    for i, show in query.shows {
      if seen.seen.shows[i] is Value(v) &&
        statement.kept.iter().find_first(k => k.name == show.name) is Some(kept) {
        looking.sees(kept, v, row, row_key)
      }
    }
    if query.on_record {
      looking.keep("*", Some(row_key), Some(row_key), None, found=true)
    }
    out.push(seen)
  }
  let handed = looking.looks.length()
  for i, path in looked_up(self.env.program, query) {
    match (first.get("_id"), statement.kept) {
      (Some(Text(id)), kept) if kept
        .iter()
        .find_first(k => k.name == "_by\{i + 1}")
        is Some(kept) =>
        // It was found by what stands there, so something does.
        looking.sees(kept, Bool(true), first, { entity: query.entity, id, })
      // That he asked is kept, and not by what.
      _ => looking.keep(path.column, None, None, None, found=false)
    }
  }
  {
    rows: out,
    more,
    looks: looking.looks,
    asked_by: looking.looks[handed:].to_owned(),
  }
}

///|
/// What has come back, once it is told that he may ask: the rows, the first of them, and the places
/// of the policies that apply.
async fn Question::judged(
  self : Question,
  statement : Statement,
  asker : Asker,
) -> (Array[@driver.SqlRow], @driver.SqlRow, Array[@plan.PolicyPlan]) raise @run.Stop {
  let query = self.query
  let rows = (asker.0)(statement.text, statement.binds) catch {
    e => raise self.tables.stop_of(e)
  }
  guard rows is [first, ..] else {
    raise Broken("\{query.name}: not even who is calling has come back")
  }
  judge(
    first,
    self.by,
    statement.whys,
    statement.kinds.map(k => k.1),
    query.name,
  )
  let applying = []
  for kind in statement.kinds {
    if applies(first, statement.whys, kind.1) {
      applying.push(kind.0)
    }
  }
  for path in given_filters(query, self.args) {
    if !applying.iter().all(p => gives(p, path)) {
      raise Refused(filter_not_allowed, at=query.name, about=None)
    }
  }
  let mut number = 0
  for arg in query.args {
    if arg.visible_by is Some(_) {
      number += 1
      if !yes(first, "_named\{number}") {
        // Whether there is no such row or he does not see it is not said.
        raise Refused(not_found, at=query.name, about=None)
      }
    }
  }
  (rows, first, applying)
}

///|
fn applies(
  row : @driver.SqlRow,
  whys : Array[Why],
  why : Int32?,
) -> Bool raise @run.Stop {
  match why {
    None => true
    Some(i) => place_of(row, whys[i].name) == 0
  }
}

///|
/// Whether the database has said yes.
fn yes(row : @driver.SqlRow, name : String) -> Bool {
  row.get(name) is Some(v) && v.as_bool() == Some(true)
}

///|
/// The columns that are only asked for because the caller has given an argument, or has chosen that
/// order. Whether every policy shows the others is made sure of when the application is opened.
fn given_filters(
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> Array[@plan.Path] raise @run.Stop {
  let out = []
  asked_if_given(query.where_, args, false, None, out)
  if query.order is Chosen(_, _) {
    for by in chosen(query, args) {
      asked_if_given(by.by, args, true, None, out)
    }
  }
  for show in query.shows {
    if show.what is Told(x, _) {
      asked_if_given(x, args, false, None, out)
    }
  }
  out
}

///|
/// `at`: the way to the row a named condition is said of.
fn asked_if_given(
  x : @plan.Ast,
  args : @plan.Cells,
  given : Bool,
  at : Array[@plan.Hop]?,
  out : Array[@plan.Path],
) -> Unit {
  let go = (x : @plan.Ast) => asked_if_given(x, args, given, at, out)
  let ask = (hops : Array[@plan.Hop], path : @plan.Path) => {
    if given {
      out.push({ ..path, hops: [..hops, ..path.hops], })
    }
  }
  match x {
    IfGiven(name, x) =>
      if !(args.get(name).unwrap_or(Null) is Null) {
        asked_if_given(x, args, true, at, out)
      }
    Cell(Line, path) => ask([], path)
    Cell(Host, path) if at is Some(hops) => ask(hops, path)
    IdOf(Line) => ask([], { from: "", hops: [], column: "id", ty: Int, })
    Held(h) => {
      let at = match (h.on, at) {
        (Line, _) => Some(h.at)
        (Host, Some(hops)) => Some([..hops, ..h.at])
        _ => None
      }
      asked_if_given(h.body, args, given, at, out)
    }
    // It asks itself whether he sees the column.
    Apply(OrHidden, [_, b]) => go(b)
    Apply(op, parts) => parts_under(op, parts).each(go)
    Beside(b) => go(b.where_)
    IsLive(_, id) => go(id)
    _ => ()
  }
}

///|
/// One row of the page as it has come back.
fn Question::row(
  self : Question,
  id : String,
  row : @driver.SqlRow,
) -> Row raise @run.Stop {
  let shows = []
  for show in self.query.shows {
    let value = () => came(row, show.name, self.query.name)
    shows.push(
      match show.what {
        Id => Shown::Value(self.tables.value(Id(self.query.entity), value()))
        Version(None) =>
          Value(Text(@plan.version_text(id, place_of(row, "_version"))))
        Version(Some(_)) =>
          match (value(), came(row, "\{show.name}#", self.query.name)) {
            (Int(version), Text(id)) =>
              Value(Text(@plan.version_text(id, version.to_int())))
            _ => Value(Null)
          }
        Told(_, ty) => Value(self.tables.value(ty, value()))
        Column(path, if_visible~) =>
          column_of(
            self.tables,
            row,
            show.name,
            path,
            if_visible,
            self.query.name,
          )
      },
    )
  }
  let keys = []
  while row.get("_k\{keys.length() + 1}") is Some(key) {
    keys.push(key)
  }
  {
    seen: { id, version: place_of(row, "_version"), shows, },
    ready: yes(row, "_until"),
    keys,
    gone: yes(row, "_gone"),
  }
}

///|
fn came(
  row : @driver.SqlRow,
  name : String,
  at : String,
) -> @driver.SqlValue raise @run.Stop {
  guard row.get(name) is Some(value) else {
    raise Broken("\{at}: \{name} has not come back")
  }
  value
}

///|
/// What `Print::brings` has brought under this name.
fn column_of(
  tables : @land.Tables,
  row : @driver.SqlRow,
  name : String,
  path : @plan.Path,
  if_visible : Bool,
  at : String,
) -> Shown raise @run.Stop {
  let value = came(row, name, at)
  if (if_visible || path.ty.secret()) && !yes(row, "\{name}?") {
    if !if_visible {
      raise Broken("\{at}: \{name} is secret, and not only whose it is may ask")
    }
    Hidden
  } else if path.ty.personal() && yes(row, "\{name}!") {
    Value(Gone)
  } else if value is Null && path.ty.nullable() {
    Value(Null)
  } else {
    Value(tables.value(path.ty, value))
  }
}

///|
/// The page and where the next one starts.
async fn Question::page(
  self : Question,
  asker : Asker,
  after : String?,
) -> (Page, Array[Look]) raise @run.Stop {
  let now = (self.env.clock)()
  let after = match after {
    Some(text) => Some(self.after(text))
    None => None
  }
  let looked = self.run(
    self.prepared(now, after~, until=None),
    asker,
    now,
    after~,
  )
  let next = if looked.more && looked.rows.last() is Some(last) {
    Some(self.cursor(last))
  } else {
    None
  }
  ({ rows: looked.rows.map(r => r.seen), next, }, looked.looks)
}

///|
/// Whether anything about this query may go on record.
fn Question::on_record(self : Question) -> Bool {
  self.query.on_record ||
  !looked_up(self.env.program, self.query).is_empty() ||
  self.query.shows
  .iter()
  .any(s => s.what is Column(path, ..) && goes_on_record(self.env.program, path))
}

///|
/// Runs it alone, or where something goes on record in a transaction of its own together with that:
/// what he has seen is handed over only after that has been committed.
async fn[T] Question::alone(
  self : Question,
  f : async (Asker) -> (T, Array[Look]) raise @run.Stop,
) -> T raise @run.Stop {
  if !self.on_record() {
    return f(Asker::alone(self.env.driver)).0
  }
  @driver.with_transaction(self.env.cap, self.env.driver, tx => {
    let (out, looks) = f(Asker::within(tx))
    keep_looks(tx, self.tables, looks)
    out
  }) catch {
    e => raise @run.Stop::from(e, at=self.query.name)
  }
}

///|
/// Runs a query in a transaction of its own, of one statement. It never goes through the engine and
/// writes no event. Where a column is kept on record, the record is written in the same
/// transaction, and the page is handed over only after that has committed.
///
/// `at_most`: fewer rows than the query allows. More are an error, and not cut off in silence.
pub async fn ask(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  after~ : String?,
  at_most? : Int32,
) -> Page raise @run.Stop {
  let question = Question::new(env, tables, by, query, args, at_most?)
  question.alone(asker => question.page(asker, after))
}

///|
/// The same within a transaction of the application, which sees what that has written. The page is
/// in the hands of the application before anything has committed, so the looks are handed over too:
/// if the transaction is rolled back, whoever opened it writes them down in another.
pub async fn ask_in(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> (Page, Array[Look]) raise @run.Stop {
  let question = Question::new(env, tables, by, query, args)
  let (page, looks) = question.page(Asker::within(tx), None)
  keep_looks(tx, tables, looks)
  (page, looks)
}

///|
/// How many there are of those the query asks for and he sees, without an end. Whoever may not ask is
/// refused and not told that there are none.
pub async fn count(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
) -> Int32 raise @run.Stop {
  let question = Question::new(env, tables, by, query, args)
  question.alone(asker => question.count(asker))
}

///|
async fn Question::count(
  self : Question,
  asker : Asker,
) -> (Int32, Array[Look]) raise @run.Stop {
  let now = (self.env.clock)()
  guard self.print(now).counted(self.query) is Some(statement) else {
    raise Refused(nobody_for(self.by), at=self.query.name, about=None)
  }
  let (_, first, _) = self.judged(statement, asker)
  let n = place_of(first, "_n")
  // Of what he sees nothing is handed over, but that he has asked by a value or for these rows is
  // on record.
  let looks = if looked_up(self.env.program, self.query).is_empty() {
    []
  } else {
    let page = self.prepared(now, after=None, until=None)
    self.run(page, asker, now, after=None).asked_by
  }
  if !self.query.on_record {
    return (n, looks)
  }
  let looking = Looking::new(self.env, self.by, [], self.query.name, now)
  looking.keep("*", None, None, None, found=n > 0)
  (n, [..looks, ..looking.looks])
}
