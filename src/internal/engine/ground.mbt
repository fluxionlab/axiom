// The rows of a dispatch, as what the rules may do is held against them.

///|
using @order {
  type At,
  type Crowds,
  type May,
  type Place,
  type Stand,
  adds_to,
  asks_line,
  goes_by,
  is_any,
  names_of,
  same_way,
}

///|
/// A row that is there goes by its id, and a key and a group by their values: two names that are not alike are of two.
/// Only of one that has not been told it cannot be said.
impl @order.Ground for Work with fn same(_, a, b) {
  if @order.is_any(a) || @order.is_any(b) {
    if @order.is_beside_all(a, b, is_new_name) {
      Some(false)
    } else {
      None
    }
  } else {
    Some(a == b)
  }
}

///|
impl @order.Ground for Work with fn told_apart(_) {
  true
}

///|
impl @order.Ground for Work with fn facts(self) {
  self.facts()
}

///|
/// All rows of a set are looked at.
impl @order.Ground for Work with fn every_row(_) {
  true
}

///|
impl @order.Ground for Work with fn callers(self) {
  self.by.map_or([], by => by.layers.map(l => (l.of, l.name, l.id)))
}

///|
impl @order.Ground for Work with fn key(_, entity, id) {
  { entity, id, }
}

///|
impl @order.Ground for Work with fn there(self, key) {
  Some(self.store.get(key) is Some(_))
}

///|
impl @order.Ground for Work with fn is_none(_, value) {
  Some(value is Null)
}

///|
/// Whether it is what a row is called that is still to be made.
fn is_new_name(id : String) -> Bool {
  id.has_prefix("born ") || id.has_prefix("key ")
}

///|
impl @order.Ground for Work with fn new_row(_, name) {
  "born \{name}"
}

///|
impl @order.Ground for Work with fn new_with_key(_, _, key, name) {
  "key \{key} \{name}"
}

///|
impl @order.Ground for Work with fn stands_as(_, _, _, name) {
  id_of_group(name)
}

///|
impl @order.Ground for Work with fn members(self, each, entity, of) {
  let all = self.store.children({ entity, column: each.within, of, })
  if each.with_new == Some(false) {
    all.filter(id => !self.made.contains({ entity, id, }))
  } else {
    all
  }
}

///|
impl @order.Ground for Work with fn row(self, key) {
  self.store.get(key).map(found => found.cells)
}

///|
impl @order.Ground for Work with fn children(self, entity, column, of) {
  self.store.children({ entity, column, of, })
}

///|
impl @order.Ground for Work with fn with_key(self, entity, key, _, cells) {
  let there = self.store
    .with_key(entity, key, cells)
    .filter(id => self.store.get({ entity, id, }) is Some(_))
  (there, !there.is_empty())
}

///|
/// Of a row that is there it is told whether this dispatch has made it, and one that has only a name of ours is still to
/// be made. One that is neither has gone, and it is not known here since when it was there.
impl @order.Ground for Work with fn newborn(self, row) {
  if self.made.contains(row) {
    Some(true)
  } else if self.store.get(row) is Some(_) {
    Some(false)
  } else if is_new_name(row.id) {
    Some(true)
  } else {
    None
  }
}

///|
impl @order.Ground for Work with fn value(self, ast, stand) {
  @eval.value(ast, self.eyes(event=stand.event, was?=stand.was, hint=true))
}

///|
impl @order.Ground for Work with fn cell(self, entity, cell, stand, host) {
  self.cell(
    entity,
    cell,
    self.eyes(host?, event=stand.event, was?=stand.was, hint=true),
  )
}

///|
impl @order.Ground for Work with fn key_name(_, entity, key, plan, cells) {
  @names.key_lock(entity, key, plan, cells)
}

///|
impl @order.Ground for Work with fn group_name(_, group, cells) {
  group_name(group, cells)
}

///|
fn group_name(group : Array[String], cells : @plan.Cells) -> String {
  "of " + group.map(c => @names.spelled(cells.get(c).unwrap_or(Null))).join("")
}

///|
/// What the declarations say, whatever the rows are.
fn Work::facts(self : Work) -> @order.Facts {
  self.run.engine.index.facts
}

///|
/// The rule as it is held against others. What the dispatch begins with is a payload, or the row that an answer or a
/// timer is about.
fn Work::held_against(self : Work, call : Call) -> @order.Rule {
  { step: call.step, payload: self.by_payload(call.event.kind), }
}

///|
fn Work::by_payload(self : Work, event : Kind) -> Bool {
  event is Start && self.start is Given(_, _, _)
}

///|
/// What the decision has handed over.
fn Work::handed(self : Work, step : @plan.StepPlan) -> May {
  let rows = []
  for key, _ in self.made {
    if self.store.now.get(key) is Some(Some(row)) {
      rows.push((key, row.cells))
    }
  }
  @order.handed(self, step, rows)
}
