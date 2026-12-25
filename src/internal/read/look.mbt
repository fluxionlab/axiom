// Running a query: what can be told without the database, the one statement, and what comes back.

///|
/// What a read needs of the application.
priv struct Site {
  driver : &@driver.DatabaseDriver
  program : @plan.Program
  clock : &@run.Clock
}

///|
fn Site::of(env : @run.Env) -> Site {
  { driver: env.driver, program: env.program, clock: env.clock, }
}

///|
fn refused(plan : @plan.RefusalPlan, at : String) -> @run.Stop {
  Refused(plan, at~, about=None)
}

///|
let not_allowed : @plan.RefusalPlan = { code: "not_allowed", status: 403, }

///|
let sign_in_expired : @plan.RefusalPlan = {
  code: "sign_in_expired",
  status: 401,
}

///|
/// What can be told of him without the database.
fn greet(by : @plan.ByPlan, now : Int64, at : String) -> Unit raise @run.Stop {
  if by.until is Some(until) && now >= until {
    raise refused(sign_in_expired, at)
  }
  if by.layers.iter().any(l => !l.hung) {
    raise refused(not_allowed, at)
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
      raise not_yet("an argument that has to name a row he sees")
    }
  }
  for name in args.keys() {
    if !query.args.iter().any(a => a.name == name) {
      raise Broken("\{query.name}: it has no argument \{name}")
    }
  }
}

///|
/// The number the database gives where something is refused, and 0 where it is not.
fn place(row : @driver.SqlRow, name : String) -> Int32 raise @run.Stop {
  guard row.get(name) is Some(v) && v.as_int() is Some(n) else {
    raise Broken("a read has come back without \{name}")
  }
  n.to_int()
}

///|
/// Whether one of the policies is for him. If not he gets the answer of the first that is for his
/// kind of caller; where none is, whoever is not signed in is asked to do so.
fn Statement::judge(
  self : Statement,
  row : @driver.SqlRow,
  by : @plan.ByPlan,
  at : String,
) -> Unit raise @run.Stop {
  match place(row, "_admit") {
    0 => ()
    n => raise refused(self.admission[n - 1], at)
  }
  let mut first : @plan.RefusalPlan? = None
  for why in self.applied {
    guard why is Some(i) else { return }
    let w = self.whys[i]
    match place(row, w.name) {
      0 => return
      n => if first is None { first = Some(w.codes[n - 1]) }
    }
  }
  raise refused(first.unwrap_or(nobody_for(by)), at)
}

///|
fn nobody_for(by : @plan.ByPlan) -> @plan.RefusalPlan {
  if by.kind is Anyone && by.layers.is_empty() {
    sign_in_required
  } else {
    not_allowed
  }
}

///|
/// The rows of one page, whether each has come to `until`, and whether there are more.
priv struct Looked {
  rows : Array[(Seen, Bool)]
  more : Bool
}

///|
/// Asks the database, once.
async fn Site::look(
  self : Site,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  until~ : @plan.Ast?,
) -> Looked raise @run.Stop {
  let (statement, _) = self.prepared(by, query, args, until~)
  self.run(statement, by, query)
}

///|
/// The statement as it is at this moment, and the entities it reads.
fn Site::prepared(
  self : Site,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
  args : @plan.Cells,
  until~ : @plan.Ast?,
) -> (Statement, Array[String]) raise @run.Stop {
  let now = self.clock.now()
  greet(by, now, query.name)
  check_args(query, args)
  if query.on_record {
    raise not_yet("a query that is put on record")
  }
  let print = Print::new(
    self.driver.dialect(),
    self.program,
    by,
    query,
    args,
    now,
  )
  guard print.page(query.at_most, until~) is Some(statement) else {
    raise refused(nobody_for(by), query.name)
  }
  (statement, statement.entities)
}

///|
async fn Site::run(
  self : Site,
  statement : Statement,
  by : @plan.ByPlan,
  query : @plan.QueryPlan,
) -> Looked raise @run.Stop {
  let rows = self.driver.query(statement.text, statement.binds) catch {
    e => raise stop_of(e)
  }
  guard rows is [first, ..] else {
    raise Broken("a query has come back with nothing at all")
  }
  statement.judge(first, by, query.name)
  let out = []
  for row in rows {
    // One row always comes, for who is calling; without a row of the query there is no id in it.
    guard row.get("_id") is Some(Text(id)) else { continue }
    if out.length() == query.at_most {
      return { rows: out, more: true, }
    }
    out.push((seen_of(query, id, row), ready(row)))
  }
  { rows: out, more: false, }
}

///|
fn ready(row : @driver.SqlRow) -> Bool {
  row.get("_until") is Some(v) && v.as_bool() == Some(true)
}

///|
fn seen_of(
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
        Id => Shown::Value(value_of(Id(query.entity), value))
        Told(_, ty) => Value(value_of(ty, value))
        Column(path, if_visible~) =>
          if if_visible &&
            !(row.get("\{show.name}?") is Some(v) && v.as_bool() == Some(true)) {
            Hidden
          } else {
            let v = value_of(path.ty, value)
            if v is Null && !path.ty.nullable() {
              raise Broken(
                "\{query.name}: \{show.name} is none, and never may be",
              )
            }
            Value(v)
          }
      },
    )
  }
  { id, version: place(row, "_version"), shows, }
}
