// What may be declared and no statement is written with. Nobody keeps a list of it: when an application
// is opened every statement it could come to is put together once, by the same functions that do it
// afterwards, and what does not come together is told.

///|
/// Where the application asks something of the database that no statement can be written for, and what it
/// is. Opened with any of it, every dispatch or question that comes to it would break off.
pub fn unwritten(
  program : @plan.Program,
  dialect : @driver.Dialect,
) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  let tables = @land.Tables::new(program, dialect)
  let tried = (at : String, put : () -> Unit raise @run.Stop) => {
    try put() catch {
      stop => {
        let what = match stop {
          Broken(why) => why
          _ => "it breaks off before the database is asked"
        }
        if !out.contains((at, what)) {
          out.push((at, what))
        }
        false
      }
    } noraise {
      _ => true
    }
  }
  let print = (
    who : @plan.WhoPlan,
    under : Array[@plan.PolicyPlan],
    args : @plan.Cells,
  ) => Print::of(program, dialect, tables, somebody_as(who), 0L, under~, args~)
  // Everything else is asked of somebody who counts, so what is wrong with that is told once.
  let known : Array[(@plan.WhoPlan, Bool)] = []
  let counts = (who : @plan.WhoPlan) => {
    if known.iter().find_first(k => k.0 == who) is Some((_, good)) {
      return good
    }
    let good = tried(who.name, () => {
      let print = print(who, [], Map([]))
      print.enter(who) |> ignore
      print.me() |> ignore
    })
    known.push((who, good))
    good
  }
  for ask in program.asks {
    counts(ask.who) |> ignore
    for named in ask.named() {
      let { who, whose, at, .. } = named
      guard counts(who) && whose.looks() else { continue }
      for way in whose.ways() {
        tried("\{ask.name}.\{at}", () => {
          let print = {
            ..print(who, [], Map([])),
            may_compare_secret: whose.by is Code(_, _, _),
          }
          guard print.enter_as_admitted(who) is Some(me) else { return }
          let asked = {
            who,
            entity: whose.to,
            ways: [way],
            by_secret: print.may_compare_secret,
            beside: [],
          }
          print.which_way(me, asked, 0, []) |> ignore
          print.me() |> ignore
        })
        |> ignore
      }
    }
  }
  if program.unfinished is Some({ who: Some(who), .. }) {
    counts(who) |> ignore
  }
  // Those by which another table is seen are among them. Each is tried with the callers it is for.
  let good : Array[String] = []
  for p in program.policies {
    guard counts(p.who) else { continue }
    let fine = tried(p.name, () => {
      let print = print(p.who, [p], Map([]))
      let host = { at: "r", entity: p.entity, }
      print.any_lets_through([], [p], host, loose=false) |> ignore
      print.me() |> ignore
    })
    if fine {
      good.push(p.name)
    }
  }
  let page = (at : String, query : @plan.QueryPlan, until : @plan.Ast?) => {
    let query = with_all(query)
    let mut fine = true
    for p in query.under {
      guard good.contains(p.name) else { continue }
      for args in orders(query) {
        fine = tried(at, () => {
            print(p.who, query.under, args).page(
              query,
              query.at_most,
              after=None,
              until~,
            )
            |> ignore
          }) &&
          fine
      }
    }
    fine
  }
  let asked : Array[String] = []
  for q in program.queries {
    if page(q.name, q, None) {
      asked.push(q.name)
    }
  }
  for w in program.waits {
    // Only one the application was opened with can be asked.
    guard program.queries.contains(w.query) else {
      out.push(
        (
          w.name,
          "it waits on the query \{w.query.name}, which is in no module: list its part in one",
        ),
      )
      continue
    }
    // What is wrong with the query is told of the query.
    guard asked.contains(w.query.name) else { continue }
    tried(w.name, () => {
      may_wait(program, w)
      page(w.name, w.query, Some(through_shows(w.until, w.query))) |> ignore
    })
    |> ignore
  }
  out
}

///|
/// Somebody of this kind, with a row in every layer.
fn somebody_as(who : @plan.WhoPlan) -> @plan.ByPlan {
  let layers : Array[@plan.StandingPlan] = []
  if who.kind is Account {
    for layer in who.layers().rev_iter() {
      guard layer.of is Some(of) else { continue }
      layers.push({
        hung: true,
        name: layer.name,
        of: of.name,
        id: "somebody",
        through: layer.layer.map(l => (l.through.column, l.as_.name)),
        gone: gone(layer),
      })
    }
  }
  {
    kind: who.kind,
    name: who.name,
    id: "somebody",
    claims: [],
    layers,
    until: None,
  }
}

///|
/// The query as it is where every argument is given: no condition is left out.
fn with_all(query : @plan.QueryPlan) -> @plan.QueryPlan {
  let given : @plan.Cells = Map([])
  for arg in query.args {
    given[arg.name] = Text("")
  }
  let sorts = (by : Array[@plan.SortPlan]) => {
    by.map(s => { ..s, by: settled(s.by, given), })
  }
  {
    ..query,
    where_: settled(query.where_, given),
    shows: query.shows.map(show => {
      match show.what {
        Told(x, ty) => { ..show, what: Told(settled(x, given), ty), }
        _ => show
      }
    }),
    order: match query.order {
      Sorted(by) => Sorted(sorts(by))
      Chosen(name, each) => Chosen(name, each.map(o => (o.0, sorts(o.1))))
      Nearest(_, ..) as nearest => nearest
    },
  }
}

///|
/// The arguments for each order the caller can choose. The others are not needed to write a statement.
fn orders(query : @plan.QueryPlan) -> Array[@plan.Cells] {
  match query.order {
    Chosen(name, each) => each.map(o => Map([(name, Text(o.0))]))
    Sorted(_) | Nearest(_, ..) => [Map([])]
  }
}
