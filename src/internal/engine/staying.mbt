// Which rows a rule may come to change is asked before anything is done, so that they are held. Then
// only that may keep a row out, or a branch, which nobody turns before the rule has its turn.

///|
/// What may change: the entity and the column, or that rows of the entity come or go.
priv struct Changes {
  cells : Map[(String, String), Unit]
  rows : Map[String, Unit]
  /// The columns that are computed: what stands in them hangs on other rows.
  computed : Map[(String, String), Unit]
}

///|
/// What these rules may change themselves, and whatever is computed from that. `born`: rows of these
/// entities come without a rule.
fn Changes::by(
  program : @plan.Program,
  steps : Array[@plan.StepPlan],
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
/// What is as firm at the turn of a rule as it was when the locks were taken.
priv struct Firm {
  /// Of a set, those parts of what it asks.
  where_ : Array[@plan.Ast]
  /// Of each arm, whether what it asks is.
  arms : Array[Bool]
}

///|
/// Of every node of what is dispatched, and every rule it causes: what nobody turns before the rule
/// has its turn.
///
/// Before it are the layers before its own; in its own layer all whose place is said, where its own
/// is, and not after it; and in any case the rule itself, for the row before this one, or for another
/// cause and the same set. Whoever has written a row holds it, and what it is foretold to write is
/// known (`Work::turning`), so here only that counts which stands elsewhere.
fn firm(
  program : @plan.Program,
  root : @plan.RootPlan,
) -> Map[(Int32, String), Firm] {
  let all = []
  let born = []
  for n, node in root.nodes {
    let layer = root.layer_of(n)
    for step in program.caused_by(root.root, node) {
      all.push((n, layer, step))
    }
    if node.from is Some({ branch: Decided | Recorded, .. }) {
      born.push(node.entity)
    }
  }
  let out = Map([])
  // Most have nobody beside them who goes before.
  let known : Map[(Int32, Int32?, String), Changes] = Map([])
  for one in all {
    let (n, layer, step) = one
    let place = step.line.map(l => l.place)
    let changes = known.get_or_init((layer, place, step.name), () => {
      let before = []
      for other in all {
        let (_, at, by) = other
        if at < layer ||
          (
            at == layer &&
            (
              by.name == step.name ||
              (
                (by.line, place) is (Some(line), Some(place)) &&
                line.place <= place
              )
            )
          ) {
          before.push(by)
        }
      }
      Changes::by(program, before, if layer > 0 { born } else { [] })
    })
    let stays = (ast : @plan.Ast) => !changes.turn(ast, step.entity, own=false)
    out[(n, step.name)] = {
      where_: match step.host {
        Each(each) => parts(each.where_).filter(stays)
        At(_) => []
      },
      arms: step.arms.map(arm => {
        match arm.if_ {
          When(cond) => stays(cond)
          Always | Otherwise | Judged(_, _, _, ..) => true
        }
      }),
    }
  }
  out
}

///|
/// In which layer the rules are done that this node causes, the first being 0.
fn @plan.RootPlan::layer_of(self : @plan.RootPlan, node : Int32) -> Int32 {
  for n = node, layer = 0 {
    match self.nodes[n].from {
      None => break layer
      Some({ branch: Decided | Recorded, .. }) => break layer + 1
      Some(from) => continue from.node, layer + 1
    }
  }
}

///|
/// What is firm for this rule when the node causes it.
fn Work::firm_for(self : Work, node : Int32, step : @plan.StepPlan) -> Firm {
  self.run.engine.index.firm
  .get_or_init(self.root.root, () => firm(self.program(), self.root))
  .get((node, step.name))
  .unwrap_or({ where_: [], arms: step.arms.map(_ => false), })
}
