///|
/// What a rule or the decision does to a row: which one it is, and at which node of the plan.
priv struct Doing {
  rule : String
  /// The node of what caused it, the place of the rule among those of that node, its branch, and the
  /// effect. By all of them the plan knows it.
  node : Int32
  step : Int32
  branch : @plan.BranchPlan
  effect : Int32
}

///|
fn Doing::of(from : @plan.FromPlan) -> Doing {
  {
    rule: from.rule,
    node: from.node,
    step: from.step,
    branch: from.branch,
    effect: from.effect,
  }
}

///|
fn Doing::from(self : Doing) -> @plan.FromPlan {
  {
    node: self.node,
    rule: self.rule,
    step: self.step,
    branch: self.branch,
    effect: self.effect,
  }
}

///|
fn Doing::origin(self : Doing) -> Array[@land.Origin] {
  [{ rule: self.rule, arm: if self.branch is Arm(i) { i } else { 0 }, }]
}

///|
/// Where the plan has what this rule brings about. What it does not have it holds no locks for, so
/// nothing of the kind may happen.
fn Work::node(
  self : Work,
  doing : Doing,
  entity : String,
  happens : @plan.HappensPlan,
) -> Int32 raise @run.Stop {
  if self.root.root is Seed {
    return 0
  }
  self.root.child(doing.from(), entity, happens) catch {
    Astray(why) => raise Broken(why)
  }
}

///|
fn Work::entity(self : Work, name : String) -> @plan.EntityPlan raise @run.Stop {
  guard self.program().entity(name) is Some(entity) else {
    raise Broken("there is no entity \{name}")
  }
  entity
}

///|
/// A whole row from what was given for it.
async fn Work::row_of(
  self : Work,
  entity : @plan.EntityPlan,
  given : @plan.Cells,
  doing : Doing,
) -> @plan.Cells {
  let cells : @plan.Cells = Map([])
  let sequences = match self.program().limits_of(entity.name) {
    Some(limits) => limits.sequences
    None => []
  }
  let at = (column : @plan.ColumnPlan) => {
    "\{doing.rule}: \{entity.name}.\{column.name}"
  }
  let seeded = self.root.root is Seed
  for name, _ in given {
    guard entity.column(name) is Some(column) else {
      raise @run.Stop::Broken(
        "\{doing.rule}: \{entity.name} has no column \{name}",
      )
    }
    // Whoever gives one would take it for written.
    if !seeded &&
      (
        column.how is (Caller(_) | Derived | Sequence | Tail(_, _)) ||
        sequences.iter().any(s => s.0 == name)
      ) {
      raise @run.Stop::Broken(
        "\{at(column)} is given, and only the framework writes it: leave it out",
      )
    }
  }
  for column in entity.columns {
    if sequences.iter().any(s => s.0 == column.name) {
      // The count goes on after the number a test gives: see `count_on`.
      if seeded && given.get(column.name) is Some(value) {
        cells[column.name] = value
      }
      continue
    }
    if seeded &&
      !(column.how is (Derived | Tail(_, _))) &&
      given.get(column.name) is Some(value) {
      cells[column.name] = value
      continue
    }
    let value = match column.how {
      // Told by the limits of the entity, and gone over above.
      Sequence => continue
      Fixed | Link | Mutable | State(_) => {
        guard given.get(column.name) is Some(value) else {
          raise @run.Stop::Broken("\{at(column)} is not given")
        }
        value
      }
      Kept(Ok(value)) => given.get(column.name).unwrap_or(value)
      Kept(Err(_)) => given.get(column.name).unwrap_or(Null)
      Caller(kind) => {
        guard self.by is Some(by) &&
          by.layers.iter().find_first(l => l.of == kind || l.name == kind)
          is Some(layer) else {
          raise @run.Stop::Broken(
            "\{at(column)}: nobody of that kind is calling",
          )
        }
        Text(layer.id)
      }
      Derived =>
        match self.run.engine.index.derived.get((entity.name, column.name)) {
          Some({ formula: Count | Sum(_), .. }) => Int(0L)
          Some({ formula: Latest(..) | Earliest(..), .. }) => Null
          // It is not kept: whoever asks reads the row above.
          _ => continue
        }
      // After all others.
      Tail(_, _) => continue
    }
    if value is Null && !column.ty.nullable() {
      raise @run.Stop::Broken("\{at(column)} is empty")
    }
    cells[column.name] = value
  }
  for sequence in sequences {
    let (column, group) = sequence
    if cells.contains(column) {
      continue
    }
    let of : @plan.Cells = Map([])
    for name in group {
      of[name] = cells.get(name).unwrap_or(Null)
    }
    cells[column] = Int(self.number(entity.name, column, of))
  }
  tails(entity, cells)
  cells
}

///|
/// The columns that are the end of another one.
fn tails(entity : @plan.EntityPlan, cells : @plan.Cells) -> Unit {
  for column in entity.columns {
    if column.how is Tail(of, n) && cells.get(of) is Some(value) {
      cells[column.name] = match value {
        Text(text) => {
          let chars = text.iter().to_array()
          let from = if chars.length() > n { chars.length() - n } else { 0 }
          Text(String::from_array(chars[from:]))
        }
        other => other
      }
    }
  }
}

///|
/// The next number within this group.
async fn Work::number(
  self : Work,
  entity : String,
  column : String,
  group : @plan.Cells,
) -> Int64 {
  if self.dry is Some(_) {
    return 0L
  }
  let at = Place::Next(
    entity,
    column,
    group_name(group.keys().collect(), group),
  )
  self.ledger.put(at, Worked(Null, true))
  // Those that rows of this very dispatch have which are there at this point. A row that is made once
  // more, as somebody else finds it, is given the one it had.
  let taken : Map[Int64, Unit] = Map([])
  for key, made in self.made {
    if key.entity == entity &&
      made.birth.get(column) is Some(Int(n)) &&
      group.iter().all(g => made.birth.get(g.0).unwrap_or(Null) == g.1) {
      taken[n] = ()
    }
  }
  for one in self.run.numbers[self.run.counted:] {
    if one.entity == entity &&
      one.column == column &&
      one.group == group &&
      !taken.contains(one.number) {
      return one.number
    }
  }
  let number = @land.next_number(
    self.run.held,
    self.store.tables,
    entity,
    column,
    group,
  )
  self.run.numbers.push({ entity, column, group, number, })
  number
}

///|
/// Puts a row there, unless one is there already that is the same thing told again. Gives back which.
async fn Work::insert(
  self : Work,
  name : String,
  given : @plan.Cells,
  doing : Doing,
  id? : String,
  by? : String,
  by_kernel~ : Array[String] = [],
) -> @plan.RowKey {
  let entity = self.entity(name)
  let node = self.node(doing, name, Born)
  // The locks come first: the number is counted, and the key looked for, under them.
  let key : @plan.RowKey = {
    entity: name,
    id: match id {
      Some(id) => id
      None => self.id_for(name, self.birth(doing, by))
    },
  }
  let before = doing.origin()
  let cells = {
    self.hold_for(node, stand_of(key, self.told(entity, given)))
    self.row_of(entity, given, doing)
  }
  self.hold_for(node, stand_of(key, cells))
  if self.replayed(entity, given, cells, doing, by_kernel) is Some(old) {
    self.come_upon.push(old)
    return old
  }
  self.points_somewhere(entity, cells, doing)
  let ledger = self.ledger
  self.made[key] = {
    // What the decision hands over belongs to the first one.
    layer: if self.layer == 0 {
      1
    } else {
      self.layer
    },
    call: self.call,
    turn: ledger.turn.map(t => t.n),
    at: ledger.tick(),
    birth: cells,
  }
  self.store.now[key] = Some({ key, cells, version: 1, event: self.event, })
  self.say_who(key, None, before)
  self.keys_written(entity, key, None, Some(cells))
  if self.ops is Some(ops) {
    ops.push(In(key, cells.copy(), self.made[key], doing))
  } else {
    self.come_in(key, None)
  }
  self.spread(key, None, Some(cells), before)
  let cells = self.cells_now(key)
  self.queue.push({ node, kind: Birth, row: Some(key), cells, })
  for column in entity.columns {
    if column.how is State(_) && cells.get(column.name) is Some(Text(state)) {
      self.enters(key, column.name, state, cells, doing, [])
    }
  }
  key
}

///|
/// Which birth this is, told by what has brought it about and not by how many there were before: whichever is
/// done first, the same one is given the same id. What nobody has written an order for goes by the ids.
/// `by`: what it comes along with, where another rule may bring that about as well, and only the first does.
/// Then it is not told by the rule.
fn Work::birth(self : Work, doing : Doing, by : String?) -> String {
  guard self.call is Some(call) else { return "\{self.made.length()}" }
  if by is Some(by) {
    return "\{self.layer} \{by} \{doing.effect}"
  }
  let cause = match (call.event.kind, call.event.row) {
    (Enters(column, state), Some(row)) =>
      "\{row.entity} \{row.id} \{column} \{state}"
    (_, Some(row)) => "\{row.entity} \{row.id}"
    (_, None) => ""
  }
  let branch = match doing.branch {
    Arm(i) => "\{i}"
    Missing => "missing"
    Nobody => "nobody"
    Newborn => "new"
    Decided => ""
  }
  "\{self.layer} \{call.step.name} \{branch} \{doing.effect} \{call.row.unwrap_or("")} \{cause}"
}

///|
/// The keys a row takes and gives up are written like cells. One that holds in some states only is
/// made sure of at the end: who takes it and who gives it up first is all the same.
fn Work::keys_written(
  self : Work,
  entity : @plan.EntityPlan,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : @plan.Cells?,
) -> Unit {
  guard self.program().limits_of(entity.name) is Some(limits) else { return }
  for i, plan in limits.keys {
    let name = (cells : @plan.Cells?) => {
      match cells {
        Some(cells) if plan.holds_in(cells) =>
          @names.key_lock(entity.name, i, plan, cells)
        _ => None
      }
    }
    if was is Some(before) &&
      now is Some(after) &&
      plan.holds_in(before) == plan.holds_in(after) &&
      plan.columns.iter().all(c => before.get(c) == after.get(c)) {
      continue
    }
    let takes = (how : Wrote) => if plan.while_ is None { how } else { Adds }
    if name(was) is Some(at) {
      self.ledger.put(
        Key(entity.name, i, at),
        takes(if now is None { Gone } else { Worked(Null, false) }),
      )
    }
    if name(now) is Some(at) {
      self.ledger.put(
        Key(entity.name, i, at),
        takes(Worked(Text(key.id), false)),
      )
    }
  }
}

///|
fn stand_of(key : @plan.RowKey, cells : @plan.Cells) -> Stand {
  { event: Kept(key, cells), was: Some(Kept(key, cells)), }
}

///|
/// What is given, and what a row is born with whoever makes it: enough to say what has to be held.
fn Work::told(
  self : Work,
  entity : @plan.EntityPlan,
  given : @plan.Cells,
) -> @plan.Cells {
  let cells = given.copy()
  for column in entity.columns {
    if !cells.contains(column.name) {
      cells[column.name] = match column.how {
        Kept(Ok(value)) => value
        Caller(kind) if self.by is Some(by) &&
          by.layers.iter().find_first(l => l.of == kind || l.name == kind)
          is Some(layer) => Text(layer.id)
        _ => Null
      }
    }
  }
  cells
}

///|
async fn Work::cells_now(self : Work, key : @plan.RowKey) -> @plan.Cells {
  match self.ask(() => self.store.get(key)) {
    Some(row) => row.cells
    None => Map([])
  }
}

///|
async fn Work::enters(
  self : Work,
  key : @plan.RowKey,
  column : String,
  state : String,
  cells : @plan.Cells,
  doing : Doing,
  arm : Array[@plan.EffectPlan],
) -> Unit {
  let node = self.node(doing, key.entity, Enters(column~, state~))
  self.entered.push({ row: key, column, state, arm, })
  self.hold_for(node, stand_of(key, cells))
  self.queue.push({ node, kind: Enters(column, state), row: Some(key), cells, })
}

///|
/// A reference that leads nowhere: an id the caller has given wrong, or an error of the application.
async fn Work::points_somewhere(
  self : Work,
  entity : @plan.EntityPlan,
  cells : @plan.Cells,
  doing : Doing,
) -> Unit {
  for column in entity.columns {
    guard column.ty.points_to() is Some(to) &&
      cells.get(column.name) is Some(Text(id)) else {
      continue
    }
    let there = self.ask(() => self.store.get({ entity: to, id, }) is Some(_))
    guard there else {
      let at = "\{entity.name}.\{column.name}"
      if self.named(id) {
        raise @run.Stop::Refused(
          { code: "not_found", status: 404, },
          at~,
          about=None,
        )
      }
      raise @run.Stop::Broken("\{doing.rule}: \{at} points at no \{to}")
    }
  }
}

///|
/// Whether the payload names this row.
fn Work::named(self : Work, id : String) -> Bool {
  guard self.start is Given(_, _, cells) else { return false }
  let mut found = false
  fn walk(value : @plan.Value) -> Unit {
    match value {
      Text(x) => if x == id { found = true }
      Many(values) => values.each(walk)
      One(cells) => cells.each((_, v) => walk(v))
      _ => ()
    }
  }

  walk(One(cells))
  found
}

///|
/// Writes these columns of a row that is there. What stays the same is not a change.
async fn Work::update(
  self : Work,
  key : @plan.RowKey,
  patch : @plan.Cells,
  hows : Map[String, Wrote],
  doing : Doing,
) -> Unit {
  let entity = self.entity(key.entity)
  guard self.ask(() => self.store.get(key)) is Some(row) else {
    raise @run.Stop::Broken(
      "\{doing.rule}: the \{key.entity} it writes is gone",
    )
  }
  let ledger = self.ledger
  for column, how in hows {
    let at = Place::Cell(key, column)
    let same = row.cells.get(column) == patch.get(column)
    ledger.put(at, how, grows=!same && how is (Adds | Worked(_, true)))
    // It was written, and is what it was: who is first makes no difference to whoever asks.
    if ledger.turn is Some(turn) {
      if same {
        turn.still[at] = doing.origin()
      } else {
        turn.still.remove(at)
      }
    }
  }
  let cells = row.cells.copy()
  let changed : @plan.Cells = Map([])
  for column, value in patch {
    if cells.get(column) == Some(value) {
      continue
    }
    guard entity.column(column) is Some(plan) else {
      raise @run.Stop::Broken(
        "\{doing.rule}: \{key.entity} has no column \{column}",
      )
    }
    if value is Null && !plan.ty.nullable() {
      raise @run.Stop::Broken(
        "\{doing.rule}: \{key.entity}.\{column} would be empty",
      )
    }
    // When it is opened every rule that writes it is asked whether it looks first. This is for one that was
    // let through all the same: whoever it names has seen what is another's, and now a second one would.
    if self.run.engine.index.once.contains((key.entity, column)) &&
      !(row.cells.get(column) is (Some(Null) | None)) {
      raise @run.Stop::Broken(
        "\{doing.rule}: \{key.entity}.\{column} is written once, and it has been written",
      )
    }
    cells[column] = value
    changed[column] = value
  }
  guard !changed.is_empty() else { return }
  tails(entity, cells)
  let node = self.node(doing, key.entity, Changed([]))
  self.hold_for(node, {
    event: Kept(key, cells),
    was: Some(Kept(key, row.cells)),
  })
  self.points_somewhere(
    { ..entity, columns: entity.columns.filter(c => changed.contains(c.name)), },
    cells,
    doing,
  )
  let by = doing.origin()
  self.keys_written(entity, key, Some(row.cells), Some(cells))
  if self.ops is Some(ops) {
    let adds : Map[String, Int64] = Map([])
    for column, how in hows {
      if how is Adds &&
        cells.get(column) is Some(Int(n)) &&
        row.cells.get(column) is Some(Int(m)) {
        adds[column] = n - m
      }
    }
    ops.push(Up(key, changed.copy(), adds, doing))
  }
  self.write(key, row, cells, by)
  if self.ops is None {
    self.come_in(key, Some(row.cells))
  }
}

///|
/// The row becomes this, and so do the columns that are computed from it.
async fn Work::write(
  self : Work,
  key : @plan.RowKey,
  row : @plan.Stored,
  cells : @plan.Cells,
  by : Array[@land.Origin],
) -> Unit {
  self.store.now[key] = Some({ ..row, cells, })
  for column, value in cells {
    if row.cells.get(column) != Some(value) {
      self.say_who(key, Some(column), by)
    }
  }
  self.spread(key, Some(row.cells), Some(cells), by)
}

///|
/// Who has made this column something else; or, without one, put the row there or taken it away. Nobody is
/// told where the rules of a layer are put together: there it is known what each has done by itself.
fn Work::say_who(
  self : Work,
  key : @plan.RowKey,
  column : String?,
  by : Array[@land.Origin],
) -> Unit {
  guard by is [_, ..] else { return }
  let all = self.origins.get_or_init(key, () => { row: [], cells: Map([]), })
  let origins = match column {
    Some(column) => all.cells.get_or_init(column, () => [])
    None => all.row
  }
  for one in by {
    if !origins.contains(one) {
      origins.push(one)
    }
  }
}

///|
/// Takes the row away, and with it those that go when it does. Whether another still points at it is
/// asked when all is done, for that one may go as well. `been`: those that have gone by this, and those whose
/// turn it is. One that is reached a second time, past another that goes along or in a circle, goes only once.
async fn Work::remove(
  self : Work,
  key : @plan.RowKey,
  doing : Doing,
  been~ : Map[@plan.RowKey, Unit] = Map([]),
) -> Unit {
  been[key] = ()
  guard self.ask(() => self.store.get(key)) is Some(row) else {
    raise @run.Stop::Broken(
      "\{doing.rule}: the \{key.entity} it removes is gone",
    )
  }
  if self.made.contains(key) {
    raise @run.Stop::Broken(
      "\{doing.rule}: a \{key.entity} was made by this very dispatch and is removed again",
    )
  }
  let node = self.node(doing, key.entity, Removed)
  self.hold_for(node, stand_of(key, row.cells))
  let ledger = self.ledger
  for one in self.pointing_at(key.entity) {
    let (entity, column, too) = one
    guard too else { continue }
    let ids = self.ask(() => {
      self.store.children({ entity, column, of: key.id, })
    })
    for id in ids {
      let key = @plan.RowKey::{ entity, id, }
      if !been.contains(key) {
        self.remove(key, doing, been~)
      }
    }
  }
  // Those that went may have changed what is computed from them.
  let last = self.ask(() => self.store.get(key)).unwrap_or(row)
  if self.ops is Some(ops) {
    ops.push(Out(key, doing))
  }
  self.store.now[key] = None
  ledger.put(There(key), Gone)
  let entity = self.entity(key.entity)
  for column in entity.columns {
    if column.how is (Mutable | State(_) | Kept(_)) {
      ledger.put(Cell(key, column.name), Gone)
    }
  }
  self.keys_written(entity, key, Some(last.cells), None)
  let by = doing.origin()
  self.say_who(key, None, by)
  self.spread(key, Some(last.cells), None, by)
}

///|
/// As with a key, what they all have come to together tells: nothing that is there may point at a row
/// that has been removed. It is asked when all is done; and also where a rule has come upon such a row
/// and cannot go on, for then this is the reason, and not an error of the application.
async fn Work::nothing_points_at_removed(self : Work) -> Unit {
  // By what is declared, and not by who was first to remove something: of several that are pointed at it is
  // always the same that is told.
  let removed = self.store.now
    .iter()
    .filter(r => r.1 is None)
    .map(r => r.0)
    .collect()
  for of in self.program().entities {
    for one in self.pointing_at(of.name) {
      let (entity, column, _) = one
      for key in removed {
        guard key.entity == of.name else { continue }
        let ids = self.ask(() => {
          self.store.children({ entity, column, of: key.id, })
        })
        if ids is [_, ..] {
          raise @run.Stop::Refused(
            { code: "still_referenced", status: 409, },
            at="\{entity}.\{column}",
            about=None,
          )
        }
      }
    }
  }
}
