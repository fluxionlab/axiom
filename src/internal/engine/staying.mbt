// Which rows a set may come to pick is asked before anything is done, so that they are held. Then
// only that part of what the set asks may keep a row out which nobody before it in the layer turns.

///|
/// What may change: the entity and the column, or that rows of the entity come or go.
priv struct Changes {
  cells : Map[(String, String), Unit]
  rows : Map[String, Unit]
  /// The columns that are computed: what stands in them hangs on other rows.
  computed : Map[(String, String), Unit]
}

///|
/// What these rules may change themselves, and whatever is computed from that.
fn Changes::by(
  program : @plan.Program,
  steps : Array[@plan.StepPlan],
) -> Changes {
  let out : Changes = {
    cells: Map([]),
    rows: Map([]),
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
      let line = (ast : @plan.Ast) => out.turn(ast, d.source)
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
            out.cells.contains((d.source, d.by)) ||
            line(d.where_)
          )
        ) {
        out.cells[(d.entity, d.column)] = ()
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
/// row itself.
fn Changes::turn(
  self : Changes,
  ast : @plan.Ast,
  line : String,
  me~ : String = "",
  own~ : Bool = true,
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
        let in_it = !own &&
          row is Some(Host | Line) &&
          from == line &&
          way is [(column, _)] &&
          !self.computed.contains((line, column))
        !in_it && self.on_the_way(from, way)
      }
      Live(who, _) =>
        who
        .layers()
        .iter()
        .any(w => {
          w.of is Some(of) &&
          (
            self.rows.contains(of.name) ||
            w.live.iter().any(t => self.turn(t.cond, "", me=of.name)) ||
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
/// Of each rule about a set, the parts of what the set asks that nobody before it turns, whom it may
/// find already done in its own layer.
///
/// Those are all whose place is said, where its own is; and in any case the rule itself: done for the
/// row before this one, or for another cause and the same set. Whoever has written a row holds it, and
/// what it is foretold to write is known (`Work::turning`), so here only that counts which stands
/// elsewhere.
fn staying(
  program : @plan.Program,
  steps : Array[@plan.StepPlan],
) -> Map[String, Array[@plan.Ast]] {
  let out = Map([])
  let in_line = steps.filter(s => s.line is Some(_))
  let those = Changes::by(program, in_line)
  for step in steps {
    guard step.host is Each(each) else { continue }
    let own = Changes::by(program, [step])
    out[step.name] = parts(each.where_).filter(p => {
      !own.turn(p, step.entity, own=false) &&
      !(step.line is Some(_) && those.turn(p, step.entity, own=false))
    })
  }
  out
}
