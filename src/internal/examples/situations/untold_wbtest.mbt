// Which rows a rule will be about is told, in most cases, before anything is done. This says of a key by which one is
// looked for when it cannot be: by the declarations alone, and apart from how the engine foresees it.

///|
/// Whether the row of this line is looked for by a key of which it cannot be told from the start what it will
/// be: it goes by what others write, or by what the rule that causes it writes, where that cannot be told.
fn by_an_untold_key(
  program : @plan.Program,
  root : @plan.RootPlan,
  line : Int32,
) -> Bool {
  let known = Known::{ program, root, }
  match root.rows[line].reach {
    Keyed(node~, key=_, cells) =>
      !cells.iter().all(c => known.is_told(node, None, c.value))
    Hosts(node~, rule~) => {
      let steps = program.caused_by(root.root, root.nodes[node])
      guard steps.search_by(s => s.name == rule) is Some(nth) &&
        steps[nth].host is At(ByKey(cells, ..) | OrBorn(cells, ..)) else {
        return false
      }
      !cells.iter().all(c => known.is_told(node, Some(nth), c.value))
    }
    _ => false
  }
}

///|
/// What is known of a dispatch before any rule is done.
priv struct Known {
  program : @plan.Program
  root : @plan.RootPlan
}

///|
fn Known::steps(self : Known, node : Int32) -> Array[@plan.StepPlan] {
  self.program.caused_by(self.root.root, self.root.nodes[node])
}

///|
/// Every rule of the dispatch, with the node that causes it and its place there.
fn Known::turns(self : Known) -> Array[(Int32, Int32, @plan.StepPlan)] {
  let out = []
  for n, _ in self.root.nodes {
    for nth, step in self.steps(n) {
      out.push((n, nth, step))
    }
  }
  out
}

///|
/// Whether one of the rules writes this column, or, where it is computed, anything it is computed from.
/// `but`: that one is left out.
fn Known::may_change(
  self : Known,
  entity : String,
  column : String,
  but? : (Int32, Int32),
) -> Bool {
  let turns = self
    .turns()
    .filter(t => !(but is Some((n, nth)) && t.0 == n && t.1 == nth))
  let effects = turns
    .map(t => {
      t.2
      .branches()
      .map(b => {
        if b.1 is Apply(all) {
          all.map(e => (t.2.entity, e))
        } else {
          []
        }
      })
      .flatten()
    })
    .flatten()
  let written = effects.any(one => {
    match one.1 {
      Set(cell) | SetIfGiven(cell) => one.0 == entity && cell.column == column
      Moves(column=c, ..) => one.0 == entity && c == column
      Rewrite(columns) => one.0 == entity && columns.contains(column)
      Born(_, ..) | Remove => false
    }
  })
  guard !written else { return true }
  guard self.program.derived
    .iter()
    .find_first(d => d.entity == entity && d.column == column)
    is Some(d) else {
    return false
  }
  let along = (from : String, way : Array[(String, String)]) => {
    let mut at = from
    way
    .iter()
    .any(one => {
      let changes = self.may_change(at, one.0, but?)
      at = one.1
      changes
    })
  }
  let asks = (ast : @plan.Ast) => {
    let mut out = false
    ast.look(line=d.source, me="", x => {
      if x is Column(_, read) && along(read.from, way_of(read)) {
        out = true
      }
    })
    out
  }
  let rows = effects.any(one => {
    match one.1 {
      Born(entity~, _) => entity == d.source
      Remove => self.program.goes_along(one.0).contains(d.source)
      _ => false
    }
  })
  match d.formula {
    Lookup(path) =>
      along(entity, [..path.hops.map(h => (h.via, h.to)), (path.column, "")])
    Count => rows || self.may_change(d.source, d.by, but?) || asks(d.where_)
    Sum(value) =>
      rows ||
      self.may_change(d.source, d.by, but?) ||
      asks(d.where_) ||
      asks(value)
    Latest(value~, by~) | Earliest(value~, by~) =>
      rows ||
      self.may_change(d.source, d.by, but?) ||
      asks(d.where_) ||
      asks(value) ||
      asks(by)
  }
}

///|
/// The columns it goes along, each with the entity it leads to, and the last with none.
fn way_of(read : @plan.ReadPlan) -> Array[(String, String)] {
  let way = read.hops().map(h => (h.via, h.to))
  if read.path is Some(path) {
    way.push((path.column, ""))
  }
  way
}

///|
/// Whether what this comes to is told from the start, for a rule that the node causes: the `nth` of them, where
/// it is one that asks. `made`: it asks when it may have made its own row already.
fn Known::is_told(
  self : Known,
  node : Int32,
  nth : Int32?,
  ast : @plan.Ast,
  made~ : Bool = false,
) -> Bool {
  let itself = self.only_turn(node, nth, made)
  let mut told = true
  ast.look(line="", me="", x => {
    guard told && x is Column(row, read) else { return }
    let way = way_of(read)
    let mut at = read.from
    // A row of the dispatch itself is asked for its first column, and the other columns are those of others.
    let of_its_own = match row {
      Some(Event | Was) => Some(column => self.event_has(node, column))
      Some(Host | After) =>
        nth.map(nth => column => self.host_has(node, nth, column))
      _ => None
    }
    for i, one in way {
      let (column, to) = one
      let known = match of_its_own {
        Some(has) if i == 0 => has(column)
        _ => !self.may_change(at, column, but?=itself)
      }
      if !known {
        told = false
      }
      at = to
    }
  })
  told
}

///|
/// A rule about one row that what the dispatch begins with causes has one turn: nothing it does itself comes
/// before that, but that it has made this row.
fn Known::only_turn(
  self : Known,
  node : Int32,
  nth : Int32?,
  made : Bool,
) -> (Int32, Int32)? {
  guard node == 0 && nth is Some(nth) else { return None }
  match self.steps(node)[nth].host {
    At(OrBorn(_, ..)) if made => None
    At(_) => Some((node, nth))
    Each(_) => None
  }
}

///|
/// Whether this column is told of the row that comes about at the node.
fn Known::event_has(self : Known, node : Int32, column : String) -> Bool {
  let it = self.root.nodes[node]
  guard it.from is Some(by) && !(by.branch is Decided) else { return true }
  let step = self.steps(by.node)[by.step]
  guard !self.may_change(it.entity, column, but=(by.node, by.step)) else {
    return false
  }
  let of = (cells : Array[@plan.CellPlan]) => {
    match cells.iter().find_first(c => c.column == column) {
      Some(cell) =>
        self.is_told(
          by.node,
          Some(by.step),
          cell.value,
          made=!(by.branch is Newborn),
        )
      None => true
    }
  }
  guard step.branches().iter().find_first(b => b.0 == by.branch)
    is Some((_, Apply(effects))) else {
    return true
  }
  // A new row has a node that says it is born, and one for the state it is born in.
  if self.root.nodes.any(n => n.happens is Born && n.from == Some(by)) {
    return match effects[by.effect] {
      Born(entity=_, cells) => of(cells)
      _ => true
    }
  }
  for effect in effects {
    match effect {
      Set(cell) | SetIfGiven(cell) if cell.column == column => return of([cell])
      Moves(column=c, ..) if c == column => return true
      _ => ()
    }
  }
  self.host_has(by.node, by.step, column)
}

///|
/// Whether this column is told of the row a rule is about, as it is when the rule has its turn.
fn Known::host_has(
  self : Known,
  node : Int32,
  nth : Int32,
  column : String,
) -> Bool {
  let step = self.steps(node)[nth]
  let all = (cells : Array[@plan.CellPlan]) => {
    cells.iter().all(c => self.is_told(node, Some(nth), c.value))
  }
  // To one row it comes once for one cause.
  let itself = if node == 0 { Some((node, nth)) } else { None }
  guard !self.may_change(step.entity, column, but?=itself) else { return false }
  match step.host {
    At(ById(id, ..) | ByMaybe(id, ..)) | Each({ of: id, .. }) =>
      self.is_told(node, Some(nth), id)
    At(ByKey(cells, ..)) => all(cells)
    At(OrBorn(cells, rest~, ..)) =>
      all(cells) && all(rest.filter(c => c.column == column))
    At(OwnRow) => self.event_has(node, column)
  }
}
