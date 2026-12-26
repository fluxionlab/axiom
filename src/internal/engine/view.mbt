///|
/// One row an expression can speak of.
priv enum At {
  /// As it is at this point of the dispatch.
  Row(@plan.RowKey)
  /// The row that caused the rule: as it is now, and once it is gone what never changed of it.
  Caused(@plan.RowKey, @plan.Cells)
  /// As it was then.
  Kept(@plan.RowKey, @plan.Cells)
  /// Not a row: a payload, an answer, or one still to be born. The entity, the id and the cells.
  Given(String, String, @plan.Cells)
}

///|
fn At::id(self : At) -> String {
  match self {
    Row(key) | Caused(key, _) | Kept(key, _) => key.id
    Given(_, id, _) => id
  }
}

///|
/// Everything an expression sees at one place of the dispatch.
priv struct Eyes {
  work : Work
  host : At?
  event : At?
  was : At?
  after : At?
  line : At?
  newborn : Bool
  /// The rows as they were before the host was changed; `After` alone sees them as they are.
  frame : Map[@plan.RowKey, @plan.Stored?]?
  /// Whom `Mine` speaks of, where it is not who calls: the entity and the id.
  me : (String, String)?
  /// Every row is counted, also those whose turn has not come.
  whole : Bool
  /// Only to guess what will be needed: nothing hangs on it, and nobody makes sure of it.
  hint : Bool
}

///|
fn Work::eyes(
  self : Work,
  host? : At,
  event? : At,
  was? : At,
  line? : At,
  newborn~ : Bool = false,
  hint~ : Bool = false,
) -> Eyes {
  {
    work: self,
    host,
    event,
    was,
    after: None,
    line,
    newborn,
    frame: None,
    me: None,
    whole: false,
    hint,
  }
}

///|
fn Eyes::at(self : Eyes, row : @plan.Row) -> At raise @eval.Short {
  let at = match row {
    Host => self.host
    Event => self.event
    Was => self.was
    After => self.after
    Line => self.line
    Beside(_) => None
  }
  guard at is Some(at) else {
    raise Wrong(
      "an expression speaks of a row that is not there: \{name_of(row)}",
    )
  }
  at
}

///|
fn name_of(row : @plan.Row) -> String {
  match row {
    Host => "the host"
    Event => "what caused it"
    Was => "what caused it, as it was"
    After => "the host after the change"
    Line => "the line"
    Beside(_) => "a row of another table"
  }
}

///|
fn Eyes::stored(
  self : Eyes,
  key : @plan.RowKey,
) -> @plan.Stored? raise @eval.Short {
  if self.frame is Some(frame) && frame.get(key) is Some(then) {
    return then
  }
  if self.frame is Some(_) {
    return self.work.store.before(key)
  }
  self.work.store.get(key)
}

///|
/// Whether the row is there. That was asked, too.
fn Eyes::there(self : Eyes, key : @plan.RowKey) -> Bool raise @eval.Short {
  let row = self.stored(key)
  if !self.hint {
    self.work.look(There(key))
    self.work.ledger.saw(There(key))
  }
  row is Some(_)
}

///|
fn Eyes::read(
  self : Eyes,
  at : At,
  column : String,
) -> @plan.Value raise @eval.Short {
  // The row itself: whose it is where the row is he. It is no column of a table, and never changes.
  if column == "id" {
    return Text(at.id())
  }
  let entity = match at {
    Row(key) | Caused(key, _) | Kept(key, _) => key.entity
    Given(entity, _, _) => entity
  }
  if self.work.run.engine.index.derived.get((entity, column))
    is Some({ formula: Lookup(path), .. }) {
    return self.walk(at, path.hops, path.column)
  }
  let from = (cells : @plan.Cells) => {
    guard cells.get(column) is Some(value) else {
      raise @eval.Short::Wrong("\{entity} has nothing in \{column}")
    }
    value
  }
  match at {
    Kept(_, cells) | Given(_, _, cells) => from(cells)
    Row(key) => {
      guard self.stored(key) is Some(row) else {
        raise Wrong("\{key.entity} \{key.id} is not there")
      }
      self.asks(key, column, from(row.cells))
    }
    Caused(key, cells) =>
      match self.stored(key) {
        Some(row) => self.asks(key, column, from(row.cells))
        None => {
          guard self.work.program().entity(entity) is Some(plan) &&
            plan.column(column) is Some({ how: Fixed | Link | Caller(_), .. }) else {
            raise Wrong("\{key.entity} \{key.id} is not there any more")
          }
          from(cells)
        }
      }
  }
}

///|
/// Somebody goes by this cell.
fn Eyes::asks(
  self : Eyes,
  key : @plan.RowKey,
  column : String,
  value : @plan.Value,
) -> @plan.Value raise @eval.Short {
  if self.hint {
    return value
  }
  let value = self.so_far(key, column, value)
  let at = Place::Cell(key, column)
  self.work.look(at)
  self.work.ledger.saw(at, value~)
  value
}

///|
/// A total without the rows of this dispatch whose turn has not come: what it would be if they came
/// one after the other.
fn Eyes::so_far(
  self : Eyes,
  key : @plan.RowKey,
  column : String,
  value : @plan.Value,
) -> @plan.Value raise @eval.Short {
  let ledger = self.work.ledger
  guard ledger.not_yet is [_, ..] && !self.whole && !ledger.sees_all else {
    return value
  }
  guard self.work.run.engine.index.derived.get((key.entity, column)) is Some(d) &&
    !(d.formula is Lookup(_)) else {
    return value
  }
  ledger.mute += 1
  self.work.quiet += 1
  defer {
    ledger.mute -= 1
    self.work.quiet -= 1
  }
  let bare = self.work.eyes()
  let worth = (row : @plan.RowKey, whole : Bool) => {
    let eyes = { ..bare, line: Some(Row(row)), whole, }
    if !@eval.holds(d.where_, eyes) {
      return 0L
    }
    match d.formula {
      Sum(ast) => if @eval.value(ast, eyes) is Int(n) { n } else { 0L }
      _ => 1L
    }
  }
  let mut missed = false
  let mut less = 0L
  for row, now in self.work.store.now {
    guard row.entity == d.source &&
      now is Some(now) &&
      now.cells.get(d.by) == Some(Text(key.id)) else {
      continue
    }
    let full = worth(row, true)
    if ledger.not_yet.contains(row) {
      missed = missed ||
        @eval.holds(d.where_, { ..bare, line: Some(Row(row)), })
      less += full
    } else {
      less += full - worth(row, false)
    }
  }
  if missed && ledger.turn is Some(turn) {
    ledger.missed["\{turn.label()} asks \{d.entity}.\{d.column}, which already counts every \{d.source} made in the same dispatch"] = ()
  }
  match (d.formula, value) {
    (Count | Sum(_), Int(n)) => Int(n - less)
    (Latest(..) | Earliest(..), _) if missed => {
      guard self.work.program().entity(d.entity) is Some(entity) &&
        entity.column(column) is Some({ ty, .. }) else {
        return value
      }
      let rows : Array[(String, &@eval.View)] = []
      for id in self.work.store.in_line(d, key.id) {
        let row : @plan.RowKey = { entity: d.source, id, }
        if !ledger.not_yet.contains(row) {
          rows.push((id, { ..bare, line: Some(At::Row(row)), }))
        }
      }
      match @derive.pick(d, ty~, rows) {
        Some((value, _)) => value
        None => Null
      }
    }
    _ => value
  }
}

///|
fn Eyes::walk(
  self : Eyes,
  from : At,
  hops : Array[@plan.Hop],
  column : String,
) -> @plan.Value raise @eval.Short {
  let mut at = from
  for hop in hops {
    match self.read(at, hop.via) {
      Text(id) => at = Row({ entity: hop.to, id, })
      Null => return Null
      Gone => return Gone
      _ => raise Wrong("\{hop.via} is not a reference")
    }
  }
  self.read(at, column)
}

///|
/// The row that is gone over, where it is this one and is looked at as it was at some other time: whoever
/// asks whether it still counted asks it of that time.
fn Eyes::as_it_was(self : Eyes, key : @plan.RowKey) -> At? {
  match self.line {
    Some(Kept(of, _) as at) if of == key => Some(at)
    _ => None
  }
}

///|
/// The row this layer of the caller has, or of whoever is asked about.
fn Eyes::mine_at(self : Eyes, entity : String) -> At raise @eval.Short {
  if self.me is Some((kind, id)) && kind == entity {
    let key = @plan.RowKey::{ entity, id, }
    return self.as_it_was(key).unwrap_or(Row(key))
  }
  guard self.work.by is Some(by) &&
    by.layers.iter().find_first(l => l.of == entity) is Some(layer) else {
    raise Wrong("nobody with a row of \{entity} is calling")
  }
  Row({ entity, id: layer.id, })
}

///|
impl @eval.View for Eyes with fn id(self, row) {
  self.at(row).id()
}

///|
impl @eval.View for Eyes with fn cell(self, row, path) {
  let at = self.at(row)
  // What was answered goes by the name of its receipt, on the row that sent the request.
  let at = if row is Event &&
    at is (Row(key) | Caused(key, _)) &&
    path.from != key.entity {
    At::Given(path.from, key.id, self.work.answer)
  } else {
    at
  }
  if row is After {
    { ..self, frame: None, }.walk(at, path.hops, path.column)
  } else {
    self.walk(at, path.hops, path.column)
  }
}

///|
impl @eval.View for Eyes with fn my_id(self) {
  if self.me is Some((_, id)) {
    return id
  }
  guard self.work.by is Some(by) else { raise Wrong("nobody is calling") }
  by.id
}

///|
impl @eval.View for Eyes with fn mine(self, path) {
  self.walk(self.mine_at(path.from), path.hops, path.column)
}

///|
impl @eval.View for Eyes with fn claim(self, name) {
  guard self.me is None && self.work.by is Some(by) else { return Null }
  for claim in by.claims {
    if claim.0 == name {
      return claim.2
    }
  }
  Null
}

///|
impl @eval.View for Eyes with fn is_live(self, who, id) {
  let mut id = id
  for layer in who.counted_by_layer() {
    let (who, terms) = layer
    guard who.of is Some(entity) else {
      raise Wrong("\{who.name} has no row to ask")
    }
    let key = @plan.RowKey::{ entity: entity.name, id, }
    guard self.as_it_was(key) is Some(_) || self.there(key) else {
      return false
    }
    let eyes = { ..self, me: Some((entity.name, id)), }
    for term in terms {
      guard @eval.holds(term.cond, eyes) else { return false }
    }
    if who.layer is Some(below) {
      match eyes.walk(Row(key), below.through.hops, below.through.column) {
        Text(next) => id = next
        _ => return false
      }
    }
  }
  true
}

///|
impl @eval.View for Eyes with fn now(self) {
  if self.hint {
    return self.work.now.unwrap_or(self.work.received)
  }
  guard self.work.now is Some(now) else {
    raise Wrong("it is asked what time it is before all is held")
  }
  self.work.now_used = true
  now
}

///|
impl @eval.View for Eyes with fn digest(self, key, text) {
  self.work.run.engine.env.digest(key, text) catch {
    _ => raise Wrong("there is no key \{key} to make a digest with")
  }
}

///|
impl @eval.View for Eyes with fn received(self) {
  self.work.received
}

///|
impl @eval.View for Eyes with fn setting(self, name) {
  guard self.work.run.engine.env.settings.get(name) is Some(value) else {
    raise Wrong("there is no setting \{name}")
  }
  if !self.hint {
    self.work.settings[name] = value
  }
  value
}

///|
impl @eval.View for Eyes with fn answer(self, name) {
  guard self.work.answer.get(name) is Some(value) else {
    raise Wrong("the answer has no \{name}")
  }
  value
}

///|
impl @eval.View for Eyes with fn newborn(self, _) {
  self.newborn
}

///|
impl @eval.View for Eyes with fn how_many(self, set) {
  guard @eval.value(set.of, self) is Text(of) else { return 0L }
  let mut n = 0L
  let had = []
  // Whoever would make one of them count holds the row they point at, and that is held.
  self.work.quiet += 1
  defer {
    self.work.quiet -= 1
  }
  for
    id in self.work.store.children({
      entity: set.entity,
      column: set.within,
      of,
    }) {
    let line = At::Row({ entity: set.entity, id, })
    if @eval.holds(set.where_, { ..self, line: Some(line), }) {
      n += 1L
      had.push(@plan.RowKey::{ entity: set.entity, id, })
    }
  }
  let ledger = self.work.ledger
  if !self.hint && ledger.mute == 0 && ledger.turn is Some(turn) {
    ledger.sweeps.push({
      turn,
      entity: set.entity,
      within: set.within,
      anchor: of,
      where_: set.where_,
      with_new: Some(true),
      at: ledger.tick(),
      had: had.filter(row => self.work.made.contains(row)),
    })
  }
  n
}
