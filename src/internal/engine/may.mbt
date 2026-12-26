// What a rule may do, told from its declaration: the places it may ask for and those it may write,
// whether its conditions hold this time or not. Of what stands in the rows only that is gone by which
// cannot be another when its turn comes: the columns that never change, and the states that nobody
// before it moves on.

///|
#derive(Eq)
priv enum Act {
  Adds
  /// A value that is the same for all in the dispatch.
  Same(@plan.Ast)
  Sets
  Moves(String, String)
  Goes
  /// A row that may come to be; with `true`, the one with its key would be taken where there is one.
  Makes(Bool)
  /// Nothing is written: who is among them tells what becomes of the others.
  Counts
  /// A row that is there comes to have this key, or has it no longer.
  Rekeys
}

///|
/// One of them: of which host it is done, and by which arm.
priv struct Does {
  act : Act
  row : @plan.RowKey?
  arm : Array[@plan.EffectPlan]
}

///|
/// A row that may come to be in this layer, which piece makes it, and what is known of it.
priv struct Coming {
  piece : Int32
  /// Whoever makes it is said to come before the one that looks.
  said : Bool
  row : @plan.RowKey
  cells : @plan.Cells
  keys : Array[Place]
}

///|
priv struct May {
  asks : Map[Place, Unit]
  does : Map[Place, Array[Does]]
  /// Those of them of which it cannot be told which row it is.
  any_asks : Array[Place]
  any_does : Array[Place]
  /// Of a set, what each of its rows may ask for and do.
  each : Array[May]
  /// The rows it may make.
  came : Array[Coming]
  /// It could not be looked through: it has to stop by itself when its turn comes.
  lost : Bool
  /// Which row, key or set it is about; empty where that cannot be told.
  mut about : String
  mut host : @plan.RowKey?
}

///|
fn May::new() -> May {
  {
    asks: Map([]),
    does: Map([]),
    any_asks: [],
    any_does: [],
    each: [],
    came: [],
    lost: false,
    about: "",
    host: None,
  }
}

///|
const ANY : String = "*"

///|
fn Place::any(self : Place) -> Bool {
  match self {
    There(row) | Cell(row, _) => row.id == ANY
    Key(_, _, name) => name == ANY
  }
}

///|
/// Whether both may be one place, where of one of them it is not known which row it is.
fn Place::like(self : Place, other : Place) -> Bool {
  match (self, other) {
    (There(a), There(b)) =>
      a.entity == b.entity && (a.id == b.id || a.id == ANY || b.id == ANY)
    (Cell(a, c), Cell(b, d)) =>
      a.entity == b.entity &&
      c == d &&
      (a.id == b.id || a.id == ANY || b.id == ANY)
    (Key(a, i, x), Key(b, j, y)) =>
      a == b && i == j && (x == y || x == ANY || y == ANY)
    _ => false
  }
}

///|
fn May::ask(self : May, at : Place) -> Unit {
  if !self.asks.contains(at) {
    self.asks[at] = ()
    if at.any() {
      self.any_asks.push(at)
    }
  }
}

///|
fn May::does_(self : May, at : Place, does : Does) -> Unit {
  if self.does.get(at) is Some(all) {
    all.push(does)
  } else {
    self.does[at] = [does]
    if at.any() {
      self.any_does.push(at)
    }
  }
}

///|
fn May::with_(self : May, other : May) -> Unit {
  for at, _ in other.asks {
    self.ask(at)
  }
  for at, all in other.does {
    for one in all {
      self.does_(at, one)
    }
  }
  self.came.append(other.came)
}

///|
fn May::asked(self : May, at : Place) -> Bool {
  if at.any() {
    return self.asks.iter().any(x => x.0.like(at))
  }
  self.asks.contains(at) || self.any_asks.iter().any(x => x.like(at))
}

///|
/// All it may do to this place.
fn May::done(self : May, at : Place) -> Array[Does] {
  if at.any() {
    let out = []
    for x, all in self.does {
      if x.like(at) {
        out.append(all)
      }
    }
    return out
  }
  if self.any_does is [] {
    return self.does.get(at).unwrap_or([])
  }
  let out = self.does.get(at).unwrap_or([]).copy()
  for x in self.any_does {
    if x.like(at) {
      out.append(self.does[x])
    }
  }
  out
}

///|
/// One piece, looked at before it is done.
priv struct Guess {
  /// The rows as the layer has found them.
  work : Work
  piece : Int32
  call : Call
  stand : Stand
  /// What those before it may write: the entity and the column.
  loose : Map[(String, String), Unit]
  /// What any of the others may write that is not said to come after it. It does not find those of
  /// which nothing is said, and yet what it does may come to count for a third only by what they do.
  shifting : Map[(String, String), Unit]
  /// One of those before it may take a row away.
  goes : Bool
  /// The keys that those before it may give to a row or take from it, and which row that is.
  keyed : Array[(Place, @plan.RowKey?)]
  /// What the others may make, those that come after it left out.
  coming : Array[Coming]
}

///|
/// The host as it is looked at: which row, and what is known of it.
priv struct Known {
  row : @plan.RowKey
  cells : @plan.Cells
}

///|
fn Work::peek(self : Work, key : @plan.RowKey) -> @plan.Stored? {
  match self.store.now.get(key) {
    Some(found) => found
    None => self.store.base.get(key).unwrap_or(None)
  }
}

///|
/// What of this row cannot be another when its turn comes.
fn Guess::known(self : Guess, row : @plan.RowKey, cells : @plan.Cells) -> Known {
  let out : @plan.Cells = Map([])
  if self.work.program().entity(row.entity) is Some(entity) {
    for column in entity.columns {
      guard cells.get(column.name) is Some(value) else { continue }
      let stays = self.work.steady(Cell(row, column.name)) ||
        (
          (column.how is State(_) || column.ty.points_to() is Some(_)) &&
          !self.loose.contains((row.entity, column.name))
        )
      if stays {
        out[column.name] = value
      }
    }
  }
  { row, cells: out, }
}

///|
/// What of these stays as it is whatever the others do, `own` being the column it writes itself.
fn Guess::settled_of(
  self : Guess,
  entity : String,
  cells : @plan.Cells,
  own : String,
) -> @plan.Cells {
  guard cells.keys().any(c => c != own && self.shifting.contains((entity, c))) else {
    return cells
  }
  let out : @plan.Cells = Map([])
  for column, value in cells {
    if column == own || !self.shifting.contains((entity, column)) {
      out[column] = value
    }
  }
  out
}

///|
/// A new row stands as it was born until somebody writes it.
fn Guess::known_new(self : Guess, one : Coming) -> Known {
  let out : @plan.Cells = Map([])
  for column, value in one.cells {
    if self.work.steady(Cell(one.row, column)) ||
      !self.loose.contains((one.row.entity, column)) {
      out[column] = value
    }
  }
  { row: one.row, cells: out, }
}

///|
fn Work::lit_of(
  self : Work,
  entity : String,
  column : String,
  value : @plan.Value,
) -> @plan.Lit? {
  guard self.program().entity(entity) is Some(plan) &&
    plan.column(column) is Some(c) else {
    return None
  }
  match value {
    Null => Some(NoValue)
    Int(n) if c.ty.bare() is Int => Some(Int(n))
    Bool(b) => Some(Bool(b))
    Text(s) if c.how is State(_) || c.ty.bare() is OneOf(_) => Some(Choice(s))
    _ => None
  }
}

///|
/// Whether it holds, where that can be told.
fn Guess::holds(
  self : Guess,
  cond : @plan.Ast,
  entity : String,
  cells : @plan.Cells,
) -> Bool? {
  let of = (entity : String, cells : @plan.Cells, column : String) => {
    cells.get(column).bind(v => self.work.lit_of(entity, column, v))
  }
  let held = cond.settled(x => {
    match x {
      Cell(Host | Line, { hops: [], column, .. }) => of(entity, cells, column)
      Cell(Event, { hops: [], column, .. }) =>
        match self.stand.event {
          Caused(key, cells) if self.work.steady(Cell(key, column)) =>
            of(key.entity, cells, column)
          _ => None
        }
      _ => None
    }
  })
  match held {
    Some(Bool(b)) => Some(b)
    _ => None
  }
}

///|
/// Everything this asks for. `me`: of whom it is asked whether he still counts.
fn Guess::reads(
  self : Guess,
  out : May,
  ast : @plan.Ast,
  host : Known?,
  me? : Known,
) -> Unit {
  match ast {
    Cell(row, path) => self.way(out, row, path.hops, path.column, host)
    Held(h) => {
      let to = self.walk(out, h.on, h.at, host)
      self.reads(out, h.body, to, me?)
    }
    Mine(path) =>
      if me is Some(_) {
        self.way(out, Host, path.hops, path.column, me)
      }
    IsLive(who, id) => {
      self.reads(out, id, host, me?)
      let id = match id {
        Cell(row, path) =>
          match
            self
            .walk(May::new(), row, path.hops, host)
            .bind(k => k.cells.get(path.column)) {
            Some(Text(id)) => id
            _ => ANY
          }
        _ => ANY
      }
      self.counts(out, who, id)
    }
    HowMany(set) => {
      self.reads(out, set.of, host)
      let any : @plan.RowKey = { entity: set.entity, id: ANY, }
      out.ask(There(any))
      self.reads(out, set.where_, Some({ row: any, cells: Map([]), }))
    }
    _ =>
      for part in ast.parts() {
        self.reads(out, part, host, me?)
      }
  }
}

///|
/// What is asked to tell whether he still counts, and all those he acts through.
fn Guess::counts(
  self : Guess,
  out : May,
  who : @plan.WhoPlan,
  id : String,
) -> Unit {
  guard who.of is Some(entity) else { return }
  let row : @plan.RowKey = { entity: entity.name, id, }
  out.ask(There(row))
  let one = match self.work.peek(row) {
    Some(found) => self.known(row, found.cells)
    None => { row, cells: Map([]), }
  }
  for term in who.live {
    self.reads(out, term.cond, None, me=one)
  }
  if who.layer is Some(layer) {
    let { hops, column, .. } = layer.through
    self.way(out, Host, hops, column, Some(one))
    let next = match
      self
      .walk(May::new(), Host, hops, Some(one))
      .bind(k => k.cells.get(column)) {
      Some(Text(id)) => id
      _ => ANY
    }
    self.counts(out, layer.as_, next)
  }
}

///|
/// The row an expression speaks of, after these references.
fn Guess::walk(
  self : Guess,
  out : May,
  row : @plan.Row,
  hops : Array[@plan.Hop],
  host : Known?,
) -> Known? {
  let start = match row {
    Host | Line | After => host
    Event =>
      match self.stand.event {
        Caused(key, cells) | Kept(key, cells) => Some(self.known(key, cells))
        Row(key) => Some(self.known(key, Map([])))
        Given(entity, id, cells) => Some({ row: { entity, id, }, cells, })
      }
    Was =>
      match self.stand.was {
        Some(Caused(key, cells) | Kept(key, cells)) =>
          Some({ row: key, cells, })
        Some(Given(entity, id, cells)) => Some({ row: { entity, id, }, cells, })
        _ => None
      }
    Beside(_) => None
  }
  guard start is Some(at) else { return None }
  let mut at = at
  for hop in hops {
    self.asks_cell(out, at, hop.via)
    let id = match at.cells.get(hop.via) {
      Some(Text(id)) => id
      _ => ANY
    }
    let row : @plan.RowKey = { entity: hop.to, id, }
    at = match self.work.peek(row) {
      Some(found) => self.known(row, found.cells)
      None => { row, cells: Map([]), }
    }
  }
  Some(at)
}

///|
fn Guess::way(
  self : Guess,
  out : May,
  row : @plan.Row,
  hops : Array[@plan.Hop],
  column : String,
  host : Known?,
) -> Unit {
  // What it was then stays what it was.
  if hops is [] && row is Was {
    return
  }
  if hops is [] &&
    row is Event &&
    self.stand.event is (Given(_, _, _) | Kept(_, _)) {
    return
  }
  guard self.walk(out, row, hops, host) is Some(at) else { return }
  self.asks_cell(out, at, column)
}

///|
fn Guess::asks_cell(
  self : Guess,
  out : May,
  at : Known,
  column : String,
) -> Unit {
  if self.work.run.engine.index.derived.get((at.row.entity, column))
    is Some({ formula: Lookup(path), .. }) {
    self.way(out, Host, path.hops, path.column, Some(at))
  } else if !self.work.steady(Cell(at.row, column)) {
    out.ask(Cell(at.row, column))
  }
}

///|
/// Whether what it comes to is the same whenever its turn comes.
fn Guess::sure(self : Guess, asts : Array[@plan.Ast], host : Known?) -> Bool {
  let out = May::new()
  for ast in asts {
    self.reads(out, ast, host)
  }
  out.asks
  .iter()
  .all(x => {
    match x.0 {
      Cell(row, column) =>
        row.id != ANY && !self.loose.contains((row.entity, column))
      _ => false
    }
  })
}

///|
/// A total that goes by this column of the row. `from` and `to`: what is known of the row before and
/// after.
fn Guess::pushes(
  self : Guess,
  out : May,
  row : @plan.RowKey,
  column : String,
  from : Array[@plan.Cells],
  to : @plan.Cells,
  by : Does,
) -> Unit {
  for d in self.work.run.engine.index.sources.get(row.entity).unwrap_or([]) {
    let valued = match d.formula {
      Count | Lookup(_) => false
      Sum(value) => asks_line(value, column)
      Latest(value~, by~) | Earliest(value~, by~) =>
        asks_line(value, column) || asks_line(by, column)
    }
    guard valued || asks_line(d.where_, column) || d.by == column else {
      continue
    }
    let counted = (cells : @plan.Cells) => {
      self.holds(d.where_, row.entity, cells)
    }
    // It counts before and after, or neither.
    if d.by != column {
      let now = counted(to)
      if from.iter().all(c => counted(c) == Some(false)) && now == Some(false) {
        continue
      }
      if !valued {
        let mine = parts(d.where_).filter(p => asks_line(p, column))
        let same = mine
          .iter()
          .all(p => {
            let now = self.holds(p, row.entity, to)
            now is Some(_) &&
            from.iter().all(c => self.holds(p, row.entity, c) == now)
          })
        if same {
          continue
        }
      }
    }
    self.push(out, d, to, by)
    if d.by == column {
      for cells in from {
        self.push(out, d, cells, by)
      }
    }
  }
}

///|
fn Guess::push(
  self : Guess,
  out : May,
  d : @plan.DerivedPlan,
  cells : @plan.Cells,
  by : Does,
) -> Unit {
  let id = match cells.get(d.by) {
    Some(Text(id)) => id
    Some(Null) => return
    _ => ANY
  }
  let up : @plan.RowKey = { entity: d.entity, id, }
  let at = Place::Cell(up, d.column)
  let one : Does = { ..by, act: Adds, }
  if out.does.get(at) is Some(all) &&
    all
    .iter()
    .any(x => x.act is Adds && x.row == by.row && physical_equal(x.arm, by.arm)) {
    return
  }
  out.does_(at, one)
  let known = match self.work.peek(up) {
    Some(found) =>
      self.settled_of(up.entity, self.known(up, found.cells).cells, "")
    None => Map([])
  }
  self.pushes(out, up, d.column, [known], known, by)
}

///|
fn Guess::writes(
  self : Guess,
  out : May,
  host : Known,
  column : String,
  act : Act,
  arm : Array[@plan.EffectPlan],
  from : Array[@plan.Cells],
  to : @plan.Cells,
) -> Unit {
  let one : Does = { act, row: Some(host.row), arm, }
  let entity = host.row.entity
  let from = from.map(c => self.settled_of(entity, c, column))
  let to = self.settled_of(entity, to, column)
  out.does_(Cell(host.row, column), one)
  self.rekeys(out, host.row, Some(column), from, to, { ..one, act: Rekeys, })
  self.pushes(out, host.row, column, from, to, one)
}

///|
/// The keys of this row that a change of the column has a bearing on; with none, all it has.
fn Guess::rekeys(
  self : Guess,
  out : May,
  row : @plan.RowKey,
  column : String?,
  from : Array[@plan.Cells],
  to : @plan.Cells,
  by : Does,
) -> Unit {
  guard self.work.program().limits_of(row.entity) is Some(limits) else {
    return
  }
  for i, plan in limits.keys {
    let mut other = false
    if column is Some(column) {
      if plan.columns.contains(column) {
        other = true
      } else if plan.while_ is Some((state, all)) && state == column {
        let inside = (cells : @plan.Cells) => {
          match cells.get(state) {
            Some(Text(s)) => Some(all.contains(s))
            _ => None
          }
        }
        let now = inside(to)
        if now is Some(_) && from.iter().all(c => inside(c) == now) {
          continue
        }
      } else {
        continue
      }
    }
    let name = if other ||
      plan.columns.iter().any(c => self.shifting.contains((row.entity, c))) {
      ANY
    } else if self.work.peek(row) is Some(found) {
      match @names.key_lock(row.entity, i, plan, found.cells) {
        Some(name) => name
        None => continue
      }
    } else {
      ANY
    }
    out.does_(Key(row.entity, i, name), by)
  }
}

///|
fn Guess::effects(
  self : Guess,
  out : May,
  then : @plan.ThenPlan,
  host : Known?,
  way : String,
) -> Unit raise @eval.Short {
  guard then is Apply(effects) else { return }
  for n, effect in effects {
    match effect {
      Set(cell) => {
        let act = match adds_to(cell.column, cell.value) {
          Some(x) => {
            self.reads(out, x, host)
            Act::Adds
          }
          None => {
            self.reads(out, cell.value, host)
            if self.work.always(cell.value, self.call.event.kind) {
              Same(cell.value)
            } else {
              Sets
            }
          }
        }
        if host is Some(host) {
          let to = host.cells.copy()
          to.remove(cell.column)
          self.writes(out, host, cell.column, act, effects, [host.cells], to)
        }
      }
      SetIfGiven(cell) => {
        self.reads(out, cell.value, host)
        if host is Some(host) {
          let to = host.cells.copy()
          to.remove(cell.column)
          self.writes(out, host, cell.column, Sets, effects, [host.cells], to)
        }
      }
      Moves(column~, from~, to~, or_refuse=_) =>
        if host is Some(host) {
          let with_ = (state : String) => {
            let cells = host.cells.copy()
            cells[column] = @plan.Value::Text(state)
            cells
          }
          let was = match host.cells.get(column) {
            Some(Text(s)) => [s]
            _ => from
          }
          self.writes(
            out,
            host,
            column,
            Moves(column, to),
            effects,
            was.map(with_),
            with_(to),
          )
        }
      Rewrite(columns) =>
        if host is Some(host) {
          for column in columns {
            let to = host.cells.copy()
            to.remove(column)
            self.writes(out, host, column, Sets, effects, [host.cells], to)
          }
        }
      Born(entity~, cells) => {
        for cell in cells {
          self.reads(out, cell.value, host)
        }
        ignore(
          self.born(out, entity, cells, host, effects, "\{way}.\{n}", false),
        )
      }
      Remove =>
        if host is Some(host) {
          self.gone(
            out,
            host,
            { act: Goes, row: Some(host.row), arm: effects, },
            0,
          )
        }
    }
  }
}

///|
fn Guess::gone(
  self : Guess,
  out : May,
  host : Known,
  by : Does,
  deep : Int32,
) -> Unit {
  let entity = host.row.entity
  let host = { ..host, cells: self.settled_of(entity, host.cells, ""), }
  out.does_(There(host.row), by)
  self.rekeys(out, host.row, None, [], Map([]), { ..by, act: Rekeys, })
  if self.work.program().entity(entity) is Some(plan) {
    for column in plan.columns {
      if !(column.how is Derived) {
        out.does_(Cell(host.row, column.name), by)
      }
    }
  }
  for d in self.work.run.engine.index.sources.get(entity).unwrap_or([]) {
    if self.holds(d.where_, entity, host.cells) != Some(false) {
      self.push(out, d, host.cells, by)
    }
  }
  if deep < 5 {
    for one in self.work.removed_too(entity) {
      self.gone(
        out,
        { row: { entity: one.0, id: ANY, }, cells: Map([]), },
        by,
        deep + 1,
      )
    }
  }
}

///|
/// What a cell of a new row holds, where it is the same whenever it is made.
fn Guess::given(
  self : Guess,
  entity : String,
  cell : @plan.CellPlan,
  host : Known?,
) -> @plan.Value? raise @eval.Short {
  guard self.sure([cell.value], host) else { return None }
  let mut plain = true
  cell.value.walk(x => {
    if x
      is (Newborn(_)
      | HowMany(_)
      | Beside(_)
      | IsLive(_, _)
      | Cell(After, _)
      | IdOf(After)
      | Held(_)) {
      plain = false
    }
  })
  guard plain else { return None }
  let at = host.map(h => {
    if self.work.peek(h.row) is Some(_) {
      At::Row(h.row)
    } else {
      Given(h.row.entity, h.row.id, h.cells)
    }
  })
  let eyes = {
    ..self.work.eyes(event=self.stand.event, was?=self.stand.was, hint=true),
    host: at,
  }
  Some(self.work.cell(entity, cell, eyes)) catch {
    NotRead(_, _) as error => raise error
    _ => None
  }
}

///|
fn Guess::born(
  self : Guess,
  out : May,
  entity : String,
  cells : Array[@plan.CellPlan],
  host : Known?,
  arm : Array[@plan.EffectPlan],
  way : String,
  takes : Bool,
) -> Coming raise @eval.Short {
  let known : @plan.Cells = Map([])
  for cell in cells {
    if self.given(entity, cell, host) is Some(value) {
      known[cell.column] = value
    }
  }
  let keys = []
  let mut id = "born \{self.piece}\{way}"
  if self.work.program().limits_of(entity) is Some(limits) {
    for i, plan in limits.keys {
      // Born in a state in which the key does not hold.
      if plan.while_ is Some((state, all)) &&
        known.get(state) is Some(Text(s)) &&
        !all.contains(s) {
        continue
      }
      if plan.columns.iter().all(c => known.contains(c)) {
        if @names.key_lock(entity, i, plan, known) is Some(name) {
          if keys is [] {
            id = "key \{i} \{name}"
          }
          keys.push(Place::Key(entity, i, name))
        }
      } else {
        keys.push(Place::Key(entity, i, ANY))
      }
    }
  }
  let row : @plan.RowKey = { entity, id, }
  let by : Does = { act: Makes(takes), row: host.map(h => h.row), arm, }
  // The number a row is given is counted on from what is there: whoever is second gets another.
  if self.work.program().limits_of(entity) is Some(limits) {
    for one in limits.sequences {
      let (column, group) = one
      let of = if group.iter().all(c => known.contains(c)) {
        "number \{group.map(c => as_name(known.get(c))).join(",")}"
      } else {
        ANY
      }
      out.does_(Cell({ entity, id: of, }, "#" + column), {
        act: Sets,
        row: None,
        arm: [],
      })
    }
  }
  out.does_(There(row), by)
  for key in keys {
    out.does_(key, by)
  }
  if self.work.program().entity(entity) is Some(plan) {
    for column in plan.columns {
      if !(column.how is Derived) {
        out.does_(Cell(row, column.name), by)
      }
    }
  }
  for d in self.work.run.engine.index.sources.get(entity).unwrap_or([]) {
    if self.holds(d.where_, entity, known) != Some(false) {
      self.push(out, d, known, by)
    }
  }
  let one : Coming = {
    piece: self.piece,
    said: false,
    row,
    cells: known,
    keys,
  }
  out.came.push(one)
  one
}

///|
/// All that may become of this host.
fn Guess::arms(self : Guess, out : May, host : Known) -> Unit raise @eval.Short {
  for i, arm in self.call.step.arms {
    let holds = match arm.if_ {
      Always | Otherwise => Some(true)
      When(cond) => {
        self.reads(out, cond, Some(host))
        self.holds(cond, host.row.entity, host.cells)
      }
      Judged(_, a, b, called=_) => {
        self.reads(out, a, Some(host))
        self.reads(out, b, Some(host))
        None
      }
    }
    if holds == Some(false) {
      continue
    }
    self.effects(out, arm.then, Some(host), ".\{host.row.id}.\{i}")
    if holds == Some(true) {
      break
    }
  }
}

///|
/// Whether the rule does nothing to such a row, and refuses nothing.
fn Guess::passes_by(self : Guess, host : Known) -> Bool {
  for arm in self.call.step.arms {
    let holds = match arm.if_ {
      Always | Otherwise => Some(true)
      When(cond) => self.holds(cond, host.row.entity, host.cells)
      Judged(_, _, _, called=_) => None
    }
    if holds == Some(false) {
      continue
    }
    guard arm.then is Skip(_) else { return false }
    if holds == Some(true) {
      return true
    }
  }
  true
}

///|
fn Guess::look(self : Guess) -> May raise @eval.Short {
  let out = May::new()
  let step = self.call.step
  let entity = step.entity
  let none = self.work.eyes(
    event=self.stand.event,
    was?=self.stand.was,
    hint=true,
  )
  let any : Known = { row: { entity, id: ANY, }, cells: Map([]), }
  let row_of = (id : String) => {
    let key : @plan.RowKey = { entity, id, }
    self.work.store.get(key).map(found => self.known(key, found.cells))
  }
  let by_id = (ast : @plan.Ast, id : @plan.Value, missing : @plan.ThenPlan?) => {
    if !self.sure([ast], None) {
      self.arms(out, any)
    } else if id is Text(id) {
      out.ask(There({ entity, id, }))
      out.host = Some({ entity, id, })
      out.about = "row \{id}"
      match row_of(id) {
        Some(host) => {
          self.arms(out, host)
          guard self.goes else { return }
        }
        None => ()
      }
    }
    if missing is Some(then) {
      self.effects(out, then, None, ".missing")
    }
  }
  // The rows that have this key or may come to have it, and whether there is none for certain.
  let by_key = (key : Int32, cells : Array[@plan.CellPlan]) => {
    for cell in cells {
      self.reads(out, cell.value, None)
    }
    guard self.sure(cells.map(c => c.value), None) else { return ([any], true) }
    let of = self.work.cells(entity, cells, none)
    let plan = self.work.store.key_plan(entity, key)
    guard @names.key_lock(entity, key, plan, of) is Some(name) else {
      return ([], true)
    }
    let at = Place::Key(entity, key, name)
    out.ask(at)
    out.about = "key \{name}"
    let hosts = []
    for id in self.work.store.with_key(entity, key, of) {
      if row_of(id) is Some(host) {
        out.ask(There(host.row))
        hosts.push(host)
      }
    }
    let mut free = hosts is [] || self.goes
    for one in self.keyed {
      if one.0.like(at) {
        free = true
        let host = match one.1 {
          Some(row) if row.id != ANY =>
            match self.work.peek(row) {
              Some(found) => self.known(row, found.cells)
              None => continue
            }
          _ => any
        }
        if !hosts.iter().any(h => h.row == host.row) {
          out.ask(There(host.row))
          hosts.push(host)
        }
      }
    }
    // What one makes of which nothing says that it is first, is not there to be found.
    for one in self.coming {
      if one.said &&
        one.row.entity == entity &&
        one.keys.iter().any(k => k.like(at)) {
        out.ask(There(one.row))
        hosts.push(self.known_new(one))
      }
    }
    (hosts, free)
  }
  match step.host {
    At(ById(ast, missing~)) => {
      self.reads(out, ast, None)
      by_id(ast, @eval.value(ast, none), missing)
    }
    At(ByMaybe(ast, none=nobody, missing~)) => {
      self.reads(out, ast, None)
      let id = @eval.value(ast, none)
      if id is Null || !self.sure([ast], None) {
        self.effects(out, nobody, None, ".nobody")
      }
      by_id(ast, id, missing)
    }
    At(OwnRow) => {
      let id = self.stand.event.id()
      out.ask(There({ entity, id, }))
      out.host = Some({ entity, id, })
      out.about = "row \{id}"
      if row_of(id) is Some(host) {
        self.arms(out, host)
      }
    }
    At(ByKey(key~, cells, missing~)) => {
      let (hosts, free) = by_key(key, cells)
      for host in hosts {
        self.arms(out, host)
      }
      if free {
        self.effects(out, missing, None, ".missing")
      }
    }
    At(OrBorn(key~, cells, rest~)) => {
      let (hosts, free) = by_key(key, cells)
      for cell in rest {
        self.reads(out, cell.value, None)
      }
      if free {
        let one = self.born(
          out,
          entity,
          [..cells, ..rest],
          None,
          [],
          ".new",
          true,
        )
        hosts.push(self.known_new(one))
      } else {
        // There is one now. It says all the same that there has to be one when it is done.
        for at, _ in out.asks {
          if at is Key(_, i, _) && i == key {
            out.does_(at, { act: Makes(true), row: None, arm: [], })
          }
        }
      }
      for host in hosts {
        self.arms(out, host)
      }
    }
    Each(each) => self.look_through(out, each, none)
  }
  out
}

///|
fn Guess::look_through(
  self : Guess,
  out : May,
  each : @plan.EachPlan,
  none : Eyes,
) -> Unit raise @eval.Short {
  let step = self.call.step
  let entity = step.entity
  self.reads(out, each.of, None)
  let one = (host : Known, new : Bool) => {
    let fits = self.holds(each.where_, entity, host.cells)
    if new {
      // One that is not among them is nothing to it, and neither is one that it passes by, unless it
      // stands in the way of another.
      if fits == Some(false) {
        return
      }
      if each.take is None && each.if_none is None && self.passes_by(host) {
        return
      }
    }
    let may = May::new()
    may.ask(There(host.row))
    self.reads(may, each.where_, Some(host))
    if each.order is By(by) {
      for column in by {
        self.asks_cell(may, host, column.0)
      }
    }
    if new {
      may.does_(There(host.row), { act: Counts, row: Some(host.row), arm: [], })
    }
    if fits != Some(false) {
      self.arms(may, host)
    }
    out.each.push(may)
    out.with_(may)
  }
  let of = if self.sure([each.of], None) {
    guard @eval.value(each.of, none) is Text(of) else { return }
    out.ask(There({ entity: each.anchor, id: of, }))
    out.about = "of \{of}"
    of
  } else {
    one({ row: { entity, id: ANY, }, cells: Map([]), }, false)
    ANY
  }
  if of != ANY {
    guard self.work.store.get({ entity: each.anchor, id: of, }) is Some(_) else {
      return
    }
    for id in self.work.store.children({ entity, column: each.within, of, }) {
      let key : @plan.RowKey = { entity, id, }
      if each.with_new == Some(false) && self.work.made.contains(key) {
        continue
      }
      if self.work.store.get(key) is Some(found) {
        one(self.known(key, found.cells), false)
      }
    }
  }
  if each.with_new != Some(false) {
    let seen : Map[@plan.RowKey, Unit] = Map([])
    for new in self.coming {
      guard new.row.entity == entity && !seen.contains(new.row) else {
        continue
      }
      match new.cells.get(each.within) {
        Some(Text(id)) if of != ANY && id != of => continue
        _ => ()
      }
      seen[new.row] = ()
      one(self.known_new(new), true)
    }
  }
}

///|
/// Two of these on one place, by two that nothing says the order of: whether it comes to the same.
/// `asks`: one of the two goes by what stands there.
fn Work::either_way(
  self : Work,
  at : Place,
  a : Act,
  b : Act,
  asks : Bool,
) -> Bool {
  match (a, b) {
    (Counts, Counts) => true
    (Counts, _) | (_, Counts) => false
    // Two that make a row with one key are told so by the key, and so is one that makes a row and one
    // that gives the key to another: when all is done there has to be one.
    (Makes(false) | Rekeys, Makes(false) | Rekeys) => true
    (Rekeys, _) | (_, Rekeys) => false
    (Adds, Adds) => !asks
    (Same(x), Same(y)) if x == y => !asks
    (Makes(_) | Goes | Moves(_, _) | Sets | Same(_), _)
    | (_, Makes(_) | Goes | Moves(_, _) | Sets | Same(_)) => {
      ignore(at)
      false
    }
  }
}

///|
/// Whether both are one transition: out of the same states into the same one, and the same is written
/// along with it and born of it. The values may be others, as those of a parameter are.
fn same_way(a : Array[@plan.EffectPlan], b : Array[@plan.EffectPlan]) -> Bool {
  guard a.length() == b.length() else { return false }
  for i, x in a {
    let same = match (x, b[i]) {
      (
        Moves(column=c, from=f, to=t, or_refuse=_),
        Moves(column=d, from=g, to=u, or_refuse=_),
      ) =>
        c == d &&
        t == u &&
        f.length() == g.length() &&
        f.iter().all(s => g.contains(s))
      (Set(x) | SetIfGiven(x), Set(y) | SetIfGiven(y)) => x.column == y.column
      (Rewrite(x), Rewrite(y)) => x == y
      (Born(entity=x, cells), Born(entity=y, others)) =>
        x == y &&
        cells.length() == others.length() &&
        cells.iter().all(c => others.iter().any(o => o.column == c.column))
      (Remove, Remove) => true
      _ => false
    }
    guard same else { return false }
  }
  true
}

///|
/// Whether both arms bring the row to the same and say the same of it.
fn same_arm(a : Array[@plan.EffectPlan], b : Array[@plan.EffectPlan]) -> Bool {
  guard a.length() == b.length() && a.iter().any(e => e is (Moves(..) | Remove)) else {
    return false
  }
  for i, x in a {
    let same = match (x, b[i]) {
      (
        Moves(column=c, from=f, to=t, or_refuse=_),
        Moves(column=d, from=g, to=u, or_refuse=_),
      ) =>
        c == d &&
        t == u &&
        f.length() == g.length() &&
        f.iter().all(s => g.contains(s))
      (x, y) => x == y
    }
    guard same else { return false }
  }
  true
}

///|
/// Once a row has been brought there by such an arm, whether the rule does nothing more to it, and to
/// no other row instead.
fn Work::rests(
  self : Work,
  step : @plan.StepPlan,
  arm : Array[@plan.EffectPlan],
) -> Bool {
  let columns = []
  let mut to : (String, String)? = None
  let mut goes = false
  for e in arm {
    match e {
      Moves(column~, to=state, ..) => {
        columns.push(column)
        to = Some((column, state))
      }
      Set(cell) | SetIfGiven(cell) => columns.push(cell.column)
      Rewrite(all) => columns.append(all)
      Remove => goes = true
      Born(entity=_, _) => ()
    }
  }
  let quiet = (then : @plan.ThenPlan?) => then is (None | Some(Skip(_)))
  if goes {
    return match step.host {
      At(ById(_, missing~)) | At(ByMaybe(_, none=_, missing~)) => quiet(missing)
      At(ByKey(key=_, _, missing~)) => quiet(Some(missing))
      At(OwnRow) => true
      At(OrBorn(key=_, _, rest=_)) => false
      Each(each) => each.take is None && each.if_none is None
    }
  }
  guard to is Some((column, state)) else { return false }
  let holds = (cond : @plan.Ast) => {
    cond.settled(x => {
      if x is Cell(Host | Line, { hops: [], column: c, .. }) && c == column {
        Some(Choice(state))
      } else {
        None
      }
    })
  }
  if step.host is Each(each) {
    if each.take is Some(_) || each.if_none is Some(_) {
      let mut turns = each.order is By(by) &&
        by.iter().any(o => columns.contains(o.0))
      each.where_.walk(x => {
        if x is Cell(Host | Line, path) &&
          (path.hops is [_, ..] || columns.contains(path.column)) {
          turns = true
        }
      })
      if turns {
        return false
      }
    }
    if holds(each.where_) == Some(Bool(false)) {
      return true
    }
  }
  ignore(self)
  for one in step.arms {
    let yes = match one.if_ {
      Always | Otherwise => Some(@plan.Lit::Bool(true))
      When(cond) => holds(cond)
      Judged(_, _, _, called=_) => None
    }
    if yes == Some(Bool(false)) {
      continue
    }
    let still = match one.then {
      Skip(_) => true
      Apply(effects) => same_way(effects, arm)
      Refuse(_) => false
    }
    guard still else { return false }
    if yes == Some(Bool(true)) {
      return true
    }
  }
  true
}

///|
/// What an arm says of a row is the same whichever of the two says it.
fn Work::says_the_same(
  self : Work,
  a : Call,
  b : Call,
  arm : Array[@plan.EffectPlan],
) -> Bool {
  let mut fixed = true
  let mut by_cause = false
  for e in arm {
    match e {
      Set(cell) => {
        if !self.always(cell.value, a.event.kind) ||
          !self.always(cell.value, b.event.kind) {
          fixed = false
        }
        if by_event(cell.value) {
          by_cause = true
        }
      }
      SetIfGiven(_) | Rewrite(_) => by_cause = true
      Born(entity=_, cells) => {
        fixed = false
        if cells.iter().any(c => by_event(c.value)) {
          by_cause = true
        }
      }
      Moves(..) | Remove => ()
    }
  }
  fixed || (!by_cause && a.line is None && b.line is None)
}

///|
/// The same rule for the same row or the same set, and nothing in it goes by what has caused it.
fn twins(a : Call, b : Call, x : May, y : May) -> Bool {
  physical_equal(a.step, b.step) &&
  x.about != "" &&
  x.about == y.about &&
  !goes_by_event(a.step)
}

///|
/// Both would make the row with this key, or take the one there is, and say the same of it.
fn make_alike(a : Call, b : Call, x : May, y : May) -> Bool {
  guard a.step.host is At(OrBorn(key=_, _, rest~)) &&
    b.step.host is At(OrBorn(key=_, _, rest=other)) else {
    return false
  }
  x.about != "" &&
  x.about == y.about &&
  a.step.entity == b.step.entity &&
  rest == other &&
  !rest.iter().any(c => by_event(c.value)) &&
  !asks_new(a.step) &&
  !asks_new(b.step)
}

///|
/// Two that nothing says the order of: where they meet; and whether whichever is second has to find
/// what the first has done, for it to come to the same.
fn Work::between(
  self : Work,
  a : Call,
  b : Call,
  x : May,
  y : May,
) -> (Array[Place], Bool) {
  if twins(a, b, x, y) {
    return ([], true)
  }
  let makes = make_alike(a, b, x, y)
  let hits = []
  let mut together = false
  // The arms of both that bring one row to the same.
  let agreed = []
  let agree = (p : Does, q : Does) => {
    guard p.row is Some(row) &&
      q.row is Some(other) &&
      row == other &&
      row.id != ANY else {
      return false
    }
    if agreed.iter().any(z => physical_equal(z, p.arm)) &&
      agreed.iter().any(z => physical_equal(z, q.arm)) &&
      same_arm(p.arm, q.arm) {
      return true
    }
    let yes = same_arm(p.arm, q.arm) &&
      self.says_the_same(a, b, p.arm) &&
      self.says_the_same(a, b, q.arm) &&
      self.rests(a.step, q.arm) &&
      self.rests(b.step, p.arm)
    if yes {
      agreed.push(p.arm)
      agreed.push(q.arm)
    }
    yes
  }
  let made = (d : Does) => makes && d.act is Makes(true)
  for at, mine in x.does {
    let theirs = y.done(at)
    guard theirs is [_, ..] else { continue }
    let asks = x.asked(at) || y.asked(at)
    let mut bad = false
    for p in mine {
      for q in theirs {
        if made(p) || made(q) {
          together = true
        } else if agree(p, q) {
          together = true
        } else if !self.either_way(at, p.act, q.act, asks) {
          bad = true
        }
      }
    }
    if bad {
      hits.push(at)
    }
  }
  if together {
    // Whichever is second sees the first: it must not go by anything else the first does.
    for pair in [(x, y), (y, x)] {
      let (reader, writer) = pair
      for at, _ in reader.asks {
        for p in writer.done(at) {
          if p.act is Counts ||
            made(p) ||
            (
              at_row(at, p.row) &&
              agreed.iter().any(z => physical_equal(z, p.arm))
            ) {
            continue
          }
          if !hits.contains(at) {
            hits.push(at)
          }
        }
      }
    }
  }
  (hits, together)
}

///|
/// The rows a decision has handed over, before any rule has begun. The first rules do not find them:
/// they go by what the decision went by.
fn Work::handed(self : Work, step : @plan.StepPlan) -> May {
  let out = May::new()
  let guess : Guess = {
    work: self,
    piece: -1,
    call: {
      step,
      event: {
        node: 0,
        kind: Start,
        row: None,
        cells: Map([]),
        causes: [],
        path: [],
      },
      place: 0,
      list: 0,
      nth: 0,
      row: None,
      rank: None,
      line: None,
    },
    stand: { event: Kept({ entity: "", id: "", }, Map([])), was: None, },
    loose: Map([]),
    shifting: Map([]),
    goes: false,
    keyed: [],
    coming: [],
  }
  for key, _ in self.made {
    guard self.store.now.get(key) is Some(Some(row)) else { continue }
    let by : Does = { act: Makes(false), row: None, arm: [], }
    out.does_(There(key), by)
    let keys = []
    if self.program().limits_of(key.entity) is Some(limits) {
      for i, plan in limits.keys {
        if plan.holds_in(row.cells) &&
          @names.key_lock(key.entity, i, plan, row.cells) is Some(name) {
          keys.push(Place::Key(key.entity, i, name))
          out.does_(Key(key.entity, i, name), by)
        }
      }
    }
    for d in self.run.engine.index.sources.get(key.entity).unwrap_or([]) {
      if guess.holds(d.where_, key.entity, row.cells) != Some(false) {
        guess.push(out, d, row.cells, by)
      }
    }
    out.came.push({ piece: -1, said: false, row: key, cells: row.cells, keys, })
  }
  out
}

///|
/// Where a rule of the first layer meets what a decision has handed over.
fn Work::meets_handed(self : Work, handed : May, may : May) -> Array[Place] {
  let hits = []
  for at, mine in handed.does {
    let theirs = may.done(at)
    guard theirs is [_, ..] else { continue }
    let asks = may.asked(at)
    if mine
      .iter()
      .any(p => theirs.iter().any(q => !self.either_way(at, p.act, q.act, asks))) {
      hits.push(at)
    }
  }
  hits
}

///|
/// Where the rows of one set meet, when nothing says which of them is first.
fn Work::rows_clash(self : Work, may : May) -> Array[Place] {
  let hits = []
  guard may.each.length() > 1 else { return hits }
  let seen : Map[Place, (Int32, Array[Act], Bool)] = Map([])
  let look = (at : Place, i : Int32, one : May) => {
    let asks = one.asked(at)
    let acts = one.done(at).map(d => d.act)
    match seen.get(at) {
      None => seen[at] = (i, acts, asks)
      Some((_, before, asked)) => {
        let asks = asks || asked
        if before
          .iter()
          .any(p => acts.iter().any(q => !self.either_way(at, p, q, asks))) &&
          !hits.contains(at) {
          hits.push(at)
        }
        for act in acts {
          if !before.contains(act) {
            before.push(act)
          }
        }
        seen[at] = (i, before, asks)
      }
    }
  }
  for i, one in may.each {
    for at, _ in one.does {
      look(at, i, one)
    }
  }
  for at in may.any_does {
    for i, one in may.each {
      for j, other in may.each {
        if i < j &&
          one.done(at) is [_, ..] &&
          other.done(at) is [_, ..] &&
          !hits.contains(at) {
          let asks = one.asked(at) || other.asked(at)
          if one
            .done(at)
            .iter()
            .any(p => {
              other
              .done(at)
              .iter()
              .any(q => !self.either_way(at, p.act, q.act, asks))
            }) {
            hits.push(at)
          }
        }
      }
    }
  }
  hits
}

///|
/// Whether the place is a cell of that row, or whether that row is there.
fn at_row(at : Place, row : @plan.RowKey?) -> Bool {
  guard row is Some(row) else { return false }
  match at {
    Cell(r, _) | There(r) => r == row
    _ => false
  }
}

///|
fn as_name(value : @plan.Value?) -> String {
  match value {
    Some(Text(t)) => "t" + t
    Some(Int(n)) => "i" + n.to_string()
    Some(Null) | None => "-"
    Some(_) => "other"
  }
}
