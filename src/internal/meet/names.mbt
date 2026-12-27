// What the check at the start answers where a dispatch looks into its rows: there is no row, only what each would be
// called. What a rule may do and where two meet is told by `@order`, by the same text for both.

///|
/// The names of one world, as one turn of a rule asks for them.
priv struct Names {
  judge : Judge
  world : World
  /// Which layer has begun: what may change is asked for as it is then.
  layer : Int32
  /// By which name the turn goes that asks.
  piece : String
  /// So many rows of a set are looked at.
  items : Int32
}

///|
impl @order.Ground for Names with fn same(self, a, b) {
  if is_any(a) || is_any(b) {
    if @order.is_beside_all(a, b, is_made_now) {
      Some(false)
    } else {
      None
    }
  } else if self.world.names.contains(a) || self.world.names.contains(b) {
    self.world.same_name(a, b)
  } else {
    self.world.asks_same(a, b)
  }
}

///|
/// Two arguments may name one row.
impl @order.Ground for Names with fn told_apart(_) {
  false
}

///|
impl @order.Ground for Names with fn every_row(_) {
  false
}

///|
impl @order.Ground for Names with fn facts(self) {
  self.world.program.plain
}

///|
impl @order.Ground for Names with fn callers(self) {
  self.world.me.map(l => (l.0, l.1, self.world.find(l.2)))
}

///|
impl @order.Ground for Names with fn key(self, entity, id) {
  self.world.row(entity, id)
}

///|
impl @order.Ground for Names with fn row(self, row) {
  if is_any(row.id) || is_made_now(row.id) {
    None
  } else {
    Some(self.world.cells(self.world.row(row.entity, row.id), self.layer))
  }
}

///|
impl @order.Ground for Names with fn there(self, row) {
  self.world.there(row, self.layer)
}

///|
/// One in the place of all: whatever is so of it is so of any of them.
impl @order.Ground for Names with fn children(self, entity, column, id) {
  let world = self.world
  let (name, fresh) = world.term("child \{entity}.\{column}@\{self.layer}", [id])
  let row = world.row(entity, name)
  if fresh {
    world.let_(row, column, self.layer, Text(id))
    world.latest[world.find(name)] = self.layer - 1
  }
  [name]
}

///|
impl @order.Ground for Names with fn members(self, each, entity, of) {
  let many = if each.take == Some(1) { 1 } else { self.items }
  let mine = []
  for n in 0..<many {
    let row = self.world.item(
      "\{self.piece} \{n}",
      each,
      entity,
      of,
      self.layer,
    )
    for other in mine {
      self.world.set_apart(other, row.id)
    }
    mine.push(row.id)
  }
  mine
}

///|
impl @order.Ground for Names with fn with_key(self, entity, key, plan, cells) {
  let world = self.world
  guard world.key_name(plan, cells) is Some(name) else { return ([], false) }
  // No row that the layer has found points at one that is only made in it.
  if plan.columns
    .iter()
    .any(c => cells.get(c) is Some(Text(id)) && is_made_now(id)) {
    return ([], false)
  }
  let row = world.row_with(entity, key, plan, name, self.layer)
  let there = world.there(row, self.layer)
  let out = if there == Some(false) { [] } else { [row.id] }
  // That one is there which is another than this one is only said for the sake of looking at it as well.
  if world.other_with(entity, key, plan, name, self.layer, row) is Some(other) {
    out.push(other.id)
  }
  (out, there == Some(true))
}

///|
impl @order.Ground for Names with fn newborn(self, row) {
  self.world.newborn(row)
}

///|
impl @order.Ground for Names with fn value(self, ast, stand) {
  self.world.eval(ast, self.layer, stand, None)
}

///|
impl @order.Ground for Names with fn cell(self, _, cell, stand, host) {
  let world = self.world
  match host {
    None => world.eval(cell.value, self.layer, stand, None)
    Some(Row(row) | Caused(row, _) | Kept(row, _)) =>
      world.eval(cell.value, self.layer, stand, Some(row))
    Some(Given(entity, id, cells)) =>
      world.eval(cell.value, self.layer, stand, Some({ entity, id, }), so=cells)
  }
}

///|
impl @order.Ground for Names with fn is_none(self, value) {
  self.world.asks_same(self.world.name(value), self.world.name(Null))
}

///|
impl @order.Ground for Names with fn told(self, value) {
  self.world.name(value).has_prefix("=")
}

///|
impl @order.Ground for Names with fn decides(self, cond, leaf) {
  self.world.atom(cond, leaf)
}

///|
impl @order.Ground for Names with fn key_name(self, _, _, plan, cells) {
  self.world.key_name(plan, cells)
}

///|
impl @order.Ground for Names with fn group_name(self, group, cells) {
  let parts = []
  for column in group {
    guard cells.get(column) is Some(value) else { return @order.ANY }
    let part = self.world.find(self.world.name(value))
    guard !is_any(part) else { return @order.ANY }
    parts.push(part)
  }
  self.world.named(parts)
}

///|
impl @order.Ground for Names with fn new_row(self, name) {
  self.world.short("?born \{name}", kind="?born ")
}

///|
impl @order.Ground for Names with fn new_with_key(_, entity, key, name) {
  "?born key \{entity}.\{key} \{name}"
}

///|
impl @order.Ground for Names with fn strange(self, what) {
  self.world.strange.push(what)
}

///|
impl @order.Ground for Names with fn saw(self, told, _, _) {
  if told is AsBorn(column) {
    self.judge.births[column] = ()
  }
}

///|
/// The others of its layer, as one turn of a rule finds them.
priv struct Others {
  judge : Judge
  d : Int32
  layer : Int32
}

///|
impl @order.Others for Others with fn loose(self, entity, column) {
  self.judge.around[self.d].loose(self.judge, entity, column)
}

///|
impl @order.Others for Others with fn shifting(self, entity, column) {
  self.judge.around[self.d].shifting(self.judge, entity, column)
}

///|
impl @order.Others for Others with fn goes(self) {
  self.judge.around[self.d].goes(self.judge)
}

///|
impl @order.Others for Others with fn later(self, guess, one, column) {
  guard self.judge.maker_of.get(one.piece) is Some(maker) else { return [] }
  let out = []
  for
    k in self.judge.around[self.d].later(
      self.judge,
      maker,
      one.row.entity,
      column,
    ) {
    let step = self.judge.tree.doings[k].step()
    if step.entity != one.row.entity || self.judge.may_find(k, one) {
      out.append(guess.written_by(step, one, column))
    }
  }
  out
}

///|
impl @order.Others for Others with fn none_made(self, entity) {
  !self.judge.makes_before(self.layer, entity)
}

///|
impl @order.Others for Others with fn as_left(self) {
  self.judge.as_left
}

///|
/// The rules of a layer by their numbers. Each may have several turns, and there are several ways in which two may come
/// of one dispatch: it is so if it is so in one of these.
impl @order.Standing for Judge with fn finds(self, i, k) {
  may_be_before(self.line(k), self.line(i)) &&
  self.near(i, k).iter().any(way => self.may_come_before(k, i, way))
}

///|
impl @order.Standing for Judge with fn comes_after(self, i, k) {
  self.is_after(i, k)
}

///|
impl @order.Standing for Judge with fn both(self, i, k) {
  !(self.near(i, k) is [])
}

///|
impl @order.Standing for Judge with fn twins(self, i, k) {
  let twins = (k : Int32) => {
    !self.is_after(i, k) &&
    self.twins.get_or_init((i, k), () => self.may_be_twins(i, k))
  }
  if i == k {
    self.layers[self.tree.doings[i].path.length()].iter().any(twins)
  } else {
    twins(k)
  }
}

///|
/// Those that are looked at together in one world, each one turn, in the order in which they are gone through.
priv struct InTurn {
  /// Whether the first comes before the second and is found by it.
  before : (Int32, Int32) -> Bool
  /// From this one on they are alike: the two that are judged.
  alike : Int32?
}

///|
impl @order.Standing for InTurn with fn finds(self, i, k) {
  (self.before)(k, i)
}

///|
impl @order.Standing for InTurn with fn comes_after(self, i, k) {
  (self.before)(i, k)
}

///|
impl @order.Standing for InTurn with fn both(_, i, k) {
  i != k
}

///|
impl @order.Standing for InTurn with fn twins(self, i, k) {
  self.alike is Some(from) && i >= from && k >= from
}
