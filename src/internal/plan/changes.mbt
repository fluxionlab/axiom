// What some rules may change, and what comes to something else by that.

///|
/// What may change: the entity and the column, or that rows of the entity come or go.
pub struct Changes {
  priv cells : Map[(String, String), Unit]
  priv rows : Map[String, Unit]
  /// The columns that are computed: what stands in them hangs on other rows.
  priv computed : Map[(String, String), Unit]
}

///|
/// What these rules may change themselves, and whatever is computed from that. `born`: rows of these
/// entities come without a rule.
pub fn Changes::by(
  program : Program,
  steps : Array[StepPlan],
  born : Array[String],
) -> Changes {
  let out : Changes = {
    cells: Map([]),
    rows: Map::from_array(born.map(entity => (entity, ()))),
    computed: Map::from_array(
      program.derived.map(d => ((d.entity, d.column), ())),
    ),
  }
  let writes = (entity : String, column : String) => {
    out.cells[(entity, column)] = ()
    if program.entity(entity) is Some(plan) {
      for c in plan.columns {
        if c.how is Tail(of, _) && of == column {
          out.cells[(entity, c.name)] = ()
        }
      }
    }
  }
  for step in steps {
    for one in step.branches() {
      guard one.1 is Apply(effects) else { continue }
      for effect in effects {
        match effect {
          Set(cell) | SetIfGiven(cell) => writes(step.entity, cell.column)
          Moves(column~, ..) => writes(step.entity, column)
          Rewrite(columns) => columns.each(c => writes(step.entity, c))
          Born(entity~, _) => out.rows[entity] = ()
          Remove => {
            out.rows[step.entity] = ()
            for entity in program.goes_along(step.entity) {
              out.rows[entity] = ()
            }
          }
        }
      }
    }
  }
  for more = true; more; {
    let mut grew = false
    for d in program.derived {
      guard !out.cells.contains((d.entity, d.column)) else { continue }
      let line = (ast : Ast) => out.turn(ast, d.source)
      let turned = match d.formula {
        Lookup(path) =>
          out.on_the_way(
            d.entity,
            [..path.hops.map(h => (h.via, h.to)), (path.column, "")],
          )
        Count => false
        Sum(value) => line(value)
        Latest(value~, by~) | Earliest(value~, by~) => line(value) || line(by)
      }
      if turned ||
        (
          !(d.formula is Lookup(_)) &&
          (
            out.rows.contains(d.source) ||
            d.by.columns().iter().any(c => out.cells.contains((d.source, c))) ||
            line(d.where_)
          )
        ) {
        out.cells[(d.entity, d.column)] = ()
        // With the first of a group comes the row that stands for them, and it goes with the last.
        if program.entity(d.entity) is Some({ projects: Some(one), .. }) &&
          one.column == d.column {
          out.rows[d.entity] = ()
        }
        grew = true
      }
    }
    continue grew
  }
  out
}

///|
/// Whether one of these columns may change, each with where it leads to, the first of a row of `from`;
/// "" where it cannot be told of what entity that is.
fn Changes::on_the_way(
  self : Changes,
  from : String,
  way : Array[(String, String)],
) -> Bool {
  let mut at = from
  for one in way {
    let (column, to) = one
    if at == "" {
      if self.cells.keys().any(c => c.1 == column) {
        return true
      }
    } else if self.cells.contains((at, column)) {
      return true
    }
    at = to
  }
  false
}

///|
/// Whether it may come to something else by these changes. `line`: the entity of the row it is about,
/// and `me` that of whoever is asked about. `own`: with `false` it does not matter what stands in that
/// row itself, and neither, with `event` being `false`, what stands in the one that causes it.
pub fn Changes::turn(
  self : Changes,
  ast : Ast,
  line : String,
  me~ : String = "",
  own~ : Bool = true,
  event~ : Bool = true,
) -> Bool {
  let mut out = false
  ast.look(line~, me~, x => {
    let yes = match x {
      Column(row, read) => {
        let from = if read.from == "" && read.before is [] {
          read.path.map_or("", p => p.from)
        } else {
          read.from
        }
        let way = read.hops().map(h => (h.via, h.to))
        if read.path is Some(path) {
          way.push((path.column, ""))
        }
        // Whoever writes the row holds it.
        let in_it = way is [(column, _)] &&
          !self.computed.contains((from, column)) &&
          (
            (!own && row is Some(Host | Line) && from == line) ||
            (!event && row is Some(Event | Was | After))
          )
        !in_it && self.on_the_way(from, way)
      }
      Live(who, _) =>
        who
        .counted_by_layer()
        .iter()
        .any(one => {
          let (w, terms) = one
          w.of is Some(of) &&
          (
            self.rows.contains(of.name) ||
            terms.iter().any(t => self.turn(t.cond, "", me=of.name)) ||
            (
              w.layer is Some(l) &&
              self.on_the_way(
                of.name,
                [
                  ..l.through.hops.map(h => (h.via, h.to)),
                  (l.through.column, ""),
                ],
              )
            )
          )
        })
      Set(set) =>
        self.rows.contains(set.entity) ||
        self.cells.contains((set.entity, set.within))
      Row(_, _) => false
    }
    if yes {
      out = true
    }
  })
  out
}

///|
/// The columns that may change, in the order of their names.
pub fn Changes::columns(self : Changes) -> Array[(String, String)] {
  let out = self.cells.keys().collect()
  out.sort_by((a, b) => {
    if a.0 == b.0 {
      by_letters(a.1, b.1)
    } else {
      by_letters(a.0, b.0)
    }
  })
  out
}

///|
/// Of these changes only that of this one column.
pub fn Changes::only(self : Changes, column : (String, String)) -> Changes {
  { ..self, cells: Map([(column, ())]), rows: Map([]), }
}

///|
/// The columns by which a rule finds its row, or the one its set hangs on, and which it may change itself. Where it has
/// several turns in one dispatch, each looks for its row by what those before it have made of them.
pub fn Program::finds_by_what_it_changes(
  self : Program,
  step : StepPlan,
) -> Array[(String, String)] {
  let found_by : Array[Ast] = match step.host {
    At(ById(id, ..)) | At(ByMaybe(id, ..)) => [id]
    At(ByKey(cells, ..)) | At(OrBorn(cells, ..)) => cells.map(c => c.value)
    At(OwnRow) => []
    Each(each) => [each.of]
  }
  let changes = Changes::by(self, [step], [])
  changes
  .columns()
  .filter(column => {
    let one = changes.only(column)
    found_by.iter().any(ast => one.turn(ast, step.entity))
  })
}
