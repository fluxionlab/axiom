// What a replay hands back: what he may see at this moment of a row he was once answered with.

///|
#derive(Eq, Debug)
pub(all) enum Now {
  Given(@plan.Cells)
  /// These columns he may not see, so none is given. For the troubles, never for the caller.
  OnlyId(Array[String])
}

///|
/// The policies by which anything of an entity is handed over: those some query stands under. One
/// that is only for whoever has the value already is none of them, as nobody is asked for one here.
fn in_use(program : @plan.Program, entity : String) -> Array[@plan.PolicyPlan] {
  let out : Array[@plan.PolicyPlan] = []
  for q in program.queries {
    if q.entity == entity {
      for p in q.under {
        if !p.only_to_exclude &&
          p.only_by.is_empty() &&
          !out.iter().any(o => o.name == p.name) {
          out.push(p)
        }
      }
    }
  }
  out
}

///|
/// A column of the row itself.
fn own_path(
  program : @plan.Program,
  entity : String,
  column : String,
) -> @plan.Path raise @run.Stop {
  guard program.entity(entity) is Some(e) && e.column(column) is Some(c) else {
    raise Broken("a replay asks \{entity}.\{column}, and there is none")
  }
  { from: entity, hops: [], column, ty: c.ty, }
}

///|
/// The columns of a row that a replay hands back, by the policies as they are at this moment. One
/// statement without a lock brings the caller, the row and all the policies ask. Not to be called
/// in a dispatch that has written something. What goes on record is written in the same transaction.
pub async fn gives_now(
  tx : &@driver.TransactionConn,
  env : @run.Env,
  tables : @land.Tables,
  by : @plan.ByPlan,
  row : @plan.RowKey,
  columns : Array[String],
  act~ : String,
  now~ : Int64,
) -> Now raise @run.Stop {
  greet(by, now, act)
  let under = in_use(env.program, row.entity)
  let print = Print::new(env, tables, by, now, under~)
  let kinds = under.filter_map(p => print.enter(p.who).map(e => (p, e.0)))
  let s = Scope::new(Nobody, { at: "r", entity: row.entity, }, loose=true)
  let cols = ["\{id_of("r")} AS _id"]
  let paths = []
  for column in columns {
    let path = own_path(env.program, row.entity, column)
    paths.push(path)
    cols.append(print.brings(s, column, path, true))
  }
  let id = print.bind("row", Id(row.entity), Text(row.id))
  let me = print.me()
  let whys = print.whys.map(w => "_me.\{w.name}")
  let lines = [
    "WITH \{me}",
    "SELECT \{["_me._admit", ..whys, ..cols].join(",\n       ")}",
    "  FROM _me LEFT JOIN \{print.from(row.entity)} r ON \{id_of("r")} = \{id}",
    ..s.joins.map(j => "  \{j.text}"),
  ]
  let (text, binds) = print.finished(lines.join("\n"))
  let rows = tx.query(text, binds) catch { e => raise tables.stop_of(e) }
  guard rows is [came] else {
    raise Broken("\{act}: the row handed back has not come as one")
  }
  match place_of(came, "_admit") {
    0 => ()
    n => raise Refused(admission(by)[n - 1].1, at=act, about=None)
  }
  guard came.get("_id") is Some(Text(_)) else { return OnlyId(columns) }
  let hidden = columns.filter(c => !yes(came, "\{c}?"))
  guard hidden.is_empty() else { return OnlyId(hidden) }
  let applying = []
  for kind in kinds {
    if applies(came, print.whys, kind.1) {
      applying.push(kind.0)
    }
  }
  let looking = Looking::new(env, by, applying, act, now)
  let out : @plan.Cells = Map([])
  for path in paths {
    guard column_of(tables, came, path.column, path, true, act) is Value(v) else {
      raise Broken("\{act}: \{path.column} is seen and is hidden")
    }
    out[path.column] = v
    if print.kept.iter().find_first(k => k.name == path.column) is Some(kept) {
      looking.sees(kept, v, came, row)
    }
  }
  keep_looks(tx, tables, looking.looks)
  Given(out)
}

///|
/// Which of these columns no policy gives this kind of caller: asked when the application is
/// opened. Empty when a replay may hand all of them back.
pub fn may_replay(
  program : @plan.Program,
  who : @plan.WhoPlan,
  entity : String,
  columns : Array[String],
) -> Array[String] {
  let under = in_use(program, entity).filter(p => is_among(who, p.who))
  columns.filter(column => {
    !under
    .iter()
    .any(p => gives(p, { from: entity, hops: [], column, ty: Int, }))
  })
}

///|
/// Whether a policy that is for `other` is for whoever comes as `who`: for anybody, or for one of the
/// layers he comes with.
fn is_among(who : @plan.WhoPlan, other : @plan.WhoPlan) -> Bool {
  match other.kind {
    Anyone => true
    System | Outside => who.kind == other.kind && who.name == other.name
    Account =>
      (who.kind is Account && who.name == other.name) ||
      (who.layer is Some(l) && is_among(l.as_, other))
  }
}
