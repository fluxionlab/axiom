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
    None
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
impl @order.Ground for Work with fn by(self) {
  self.by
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
impl @order.Ground for Work with fn with_key(self, entity, key, cells) {
  self.store.with_key(entity, key, cells)
}

///|
impl @order.Ground for Work with fn made(self, row) {
  self.made.contains(row)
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
