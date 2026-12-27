// Two rows with one key. That there is only one row with a key is so before a dispatch, and has to be so again when all
// of it is done. In between two may have it: one is born with the key that another has, or a row that was there
// comes to have it. Whoever looks for the row with this key in a later layer finds both, and is refused; so it
// matters to it when somebody takes the key from one of them, or takes one of them away.

///|
/// In which layers a row may come to have a key that another has. Whoever makes a row only where there is none with
/// this very key gives it to no second one.
priv struct Twice {
  births : Array[Int32]
  changes : Array[Int32]
}

///|
/// By entity and by the place of the key. A key that is not in it has one row at most, the whole time.
fn Facts::twice(
  self : Facts,
  tree : @locks.Tree,
) -> Map[(String, Int32), Twice] {
  let out : Map[(String, Int32), Twice] = Map([])
  let of = (entity : String, key : Int32) => {
    out.get_or_init((entity, key), () => { births: [], changes: [], })
  }
  let keys_of = (entity : String) => {
    match self.limits_of(entity) {
      Some(limits) => limits.keys
      None => []
    }
  }
  if tree.root is Asked(name) && self.ask(name) is Some(ask) {
    for entity in ask.appends {
      for i, _ in keys_of(entity) {
        of(entity, i).births.push(0)
      }
    }
  }
  for d in tree.doings {
    let layer = d.path.length()
    let step = d.step()
    let sought = match self.plain.sure_of(step) {
      Some({ key, same_key: true, .. }) => Some(key)
      _ => None
    }
    for one in step.branches() {
      guard one.1 is Apply(effects) else { continue }
      for effect in effects {
        let written = match effect {
          Born(entity~, _) => {
            for i, _ in keys_of(entity) {
              if !(entity == step.entity &&
                one.0 is (Newborn | Missing) &&
                sought == Some(i)) {
                of(entity, i).births.push(layer)
              }
            }
            continue
          }
          Remove => continue
          Set(cell) | SetIfGiven(cell) => [cell.column]
          Moves(column~, ..) => [column]
          Rewrite(columns) => columns
        }
        for i, plan in keys_of(step.entity) {
          let gives = written
            .iter()
            .any(c => {
              plan.columns.contains(c) ||
              plan.columns
              .iter()
              .any(x => {
                self.plain.column(step.entity, x)
                is Some({ how: Tail(of, _), .. }) &&
                of == c
              })
            })
          let state = plan.while_ is Some((state, all)) &&
            written.contains(state) &&
            !(effect is Moves(from~, to~, ..) &&
            (!all.contains(to) || from.iter().all(s => all.contains(s))))
          if gives || state {
            of(step.entity, i).changes.push(layer)
          }
        }
      }
    }
  }
  out
}

///|
/// Whether two rows may have this key when the layer begins.
fn World::may_be_two(
  self : World,
  entity : String,
  key : Int32,
  layer : Int32,
) -> Bool {
  self.twice.get((entity, key)) is Some(all) &&
  (
    all.births.iter().any(l => l < layer) ||
    all.changes.iter().any(l => l < layer)
  )
}

///|
/// Whether two that have this key, of whose columns none ever changes, are one row: both were there before the first
/// layer that gives it to another.
fn World::one_by_key(
  self : World,
  entity : String,
  key : Int32,
  a : String,
  b : String,
) -> Bool {
  guard self.twice.get((entity, key)) is Some(all) else {
    return !self.takes.contains(entity) || self.both_there(a, b, None)
  }
  let first = all.births
    .iter()
    .fold(init=100, (x, y) => if y < x { y } else { x })
  let before = (id : String) => self.latest.get(id) is Some(x) && x < first
  (!self.takes.contains(entity) && before(a) && before(b)) ||
  self.both_there(a, b, Some(first))
}

///|
/// The other row that has the key when the layer begins, where two may have it: `one` is the first. It may be any that
/// is spoken of, or none of them; it has a name of its own, so that it does not matter who is looked at first.
fn World::other_with(
  self : World,
  entity : String,
  key : Int32,
  plan : @plan.KeyPlan,
  name : String,
  layer : Int32,
  one : @plan.RowKey,
) -> @plan.RowKey? {
  guard self.may_be_two(entity, key, layer) &&
    self.names.get(name) is Some(parts) &&
    self.twice.get((entity, key)) is Some(all) &&
    !is_any(one.id) else {
    return None
  }
  // Its name says whose other it is: who is taken for the first may be another once more is known.
  let (id, fresh) = self.term(
    "other key \{entity}.\{key}@\{layer}",
    [..self.found(if plan.pair { "pair " } else { "" }, parts), one.id],
  )
  let row = self.row(entity, id)
  if fresh {
    self.is_there(row, layer)
    self.has_key(row, plan, parts, layer)
  }
  self.set_apart(row.id, one.id)
  // Of two of which one has only been born with it, one was not there before.
  if !all.changes.iter().any(l => l < layer) {
    let first = all.births
      .iter()
      .fold(init=100, (x, y) => if y < x { y } else { x })
    let before = (id : String) => {
      self.latest.get(self.find(id)) is Some(x) && x < first
    }
    if before(row.id) && before(one.id) {
      self.dead = true
    }
  }
  Some(self.row(entity, id))
}

///|
/// Says that the row has the key when the layer begins.
fn World::has_key(
  self : World,
  row : @plan.RowKey,
  plan : @plan.KeyPlan,
  parts : Array[String],
  layer : Int32,
) -> Unit {
  if !plan.pair {
    for i, c in plan.columns {
      self.let_(row, c, layer, self.value(parts[i]))
    }
  }
  if plan.while_ is Some((state, all)) {
    // It has the key because it is in one of these states: whoever is in another is not this one.
    ignore(self.cell(row, state, layer))
    if self.kid_of.get((self.find(row.id), "\{state}@\{layer}")) is Some(name) {
      self.domain[name] = all.map(s => "=\{s}")
    }
  }
}
