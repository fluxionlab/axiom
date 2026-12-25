// Asking a query: what can be told without the database, the one statement, and what comes back.

///|
/// The query is the one the application was opened with: what was made sure of when it was opened was
/// made sure of for that one.
fn is_declared(env : @run.Env, query : @plan.QueryPlan) -> Unit raise @run.Stop {
  guard env.program.queries.iter().find_first(q => q.name == query.name)
    is Some(declared) &&
    (physical_equal(declared, query) || declared == query) else {
    raise Broken("\{query.name}: not a query this application was opened with")
  }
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
    if arg.visible_by is Some(_) {
      raise not_yet("\{query.name}: an argument that has to name a row he sees")
    }
  }
  for name in args.keys() {
    if !query.args.iter().any(a => a.name == name) {
      raise Broken("\{query.name}: it has no argument \{name}")
    }
  }
}

///|
/// The statement as it is at this moment.
fn prepared(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  until~ : @plan.Ast?,
) -> Statement raise @run.Stop {
  is_declared(env, query)
  let now = (env.clock)()
  greet(by, now, query.name)
  check_args(query, args)
  if query.on_record {
    raise not_yet("\{query.name}: a query that is put on record")
  }
  let print = Print::new(env, tables, by, now, under=query.under, args~)
  guard print.page(query, query.at_most, until~) is Some(statement) else {
    raise Refused(nobody_for(by), at=query.name, about=None)
  }
  statement
}

///|
/// The rows of one page, whether each has come to `until`, and whether there are more.
priv struct Looked {
  rows : Array[(Seen, Bool)]
  more : Bool
}

///|
async fn Statement::run(
  self : Statement,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
) -> Looked raise @run.Stop {
  let rows = env.driver.query(self.text, self.binds) catch {
    e => raise tables.stop_of(e)
  }
  guard rows is [first, ..] else {
    raise Broken("\{query.name}: not even who is calling has come back")
  }
  judge(first, by, self.whys, self.kinds, query.name)
  let out = []
  for row in rows {
    // One row always comes, for who is calling; without a row of the query there is no id in it.
    guard row.get("_id") is Some(Text(id)) else { continue }
    if out.length() == query.at_most {
      return { rows: out, more: true, }
    }
    out.push((seen_of(tables, query, id, row), yes(row, "_until")))
  }
  { rows: out, more: false, }
}

///|
/// Whether the database has said yes.
fn yes(row : @driver.SqlRow, name : String) -> Bool {
  row.get(name) is Some(v) && v.as_bool() == Some(true)
}

///|
fn seen_of(
  tables : @land.Tables,
  query : @plan.QueryPlan,
  id : String,
  row : @driver.SqlRow,
) -> Seen raise @run.Stop {
  let shows = []
  for show in query.shows {
    guard row.get(show.name) is Some(value) else {
      raise Broken("\{query.name}: \{show.name} has not come back")
    }
    shows.push(
      match show.what {
        Id => Shown::Value(tables.value(Id(query.entity), value))
        Told(_, ty) => Value(tables.value(ty, value))
        Column(path, if_visible~) =>
          if if_visible && !yes(row, "\{show.name}?") {
            Hidden
          } else if value is Null && path.ty.nullable() {
            Value(Null)
          } else {
            Value(tables.value(path.ty, value))
          }
      },
    )
  }
  { id, version: place_of(row, "_version"), shows, }
}

///|
/// Runs a query in a transaction of its own, of one statement. It never goes through the engine and
/// writes no event. Where a column is kept on record, the record is written in the same
/// transaction, and the page is handed over only after that has committed.
pub async fn ask(
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  after~ : String?,
) -> Page raise @run.Stop {
  if after is Some(_) {
    raise not_yet("\{query.name}: the page after another")
  }
  let looked = prepared(env, tables, by, query, args, until=None).run(
    env, tables, by, query,
  )
  if looked.more && query.at_most > 1 {
    raise not_yet("\{query.name}: the page after another")
  }
  { rows: looked.rows.map(r => r.0), next: None, }
}
