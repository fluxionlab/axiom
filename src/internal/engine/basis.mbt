///|
/// Whether a condition bounds anything. That two totals are equal says only that the books are
/// even: both may be too large or too small.
fn Work::bounds(self : Work, entity : String, part : @plan.Ast) -> Bool {
  guard part is Apply(Equal, _) else { return true }
  let mut totals = 0
  let mut other = false
  part.walk(x => {
    if x is Cell(Host, { hops: [], column, .. }) {
      if self.run.engine.index.facts.derived.get((entity, column))
        is Some({ formula: Count | Sum(_), .. }) {
        totals += 1
      } else {
        other = true
      }
    }
  })
  other || totals < 2
}

///|
/// The totals of the rows of a set, on the row it belongs to, and how each is computed; only those that go
/// by this column of its rows, where one is given. Which row is the last of them says nothing of the others,
/// so that is none.
fn Work::totals_of(
  self : Work,
  set : Children,
  column : String?,
) -> Array[(Place, @plan.DerivedPlan)] {
  let out : Array[(Place, @plan.DerivedPlan)] = []
  for d in self.run.engine.index.facts.sources.get(set.entity).unwrap_or([]) {
    guard d.by == Refers(set.column) && d.formula is (Count | Sum(_)) else {
      continue
    }
    let looks = match (column, d.formula) {
      (None, _) => true
      (Some(c), Sum(value)) => asks_line(d.where_, c) || asks_line(value, c)
      (Some(c), _) => asks_line(d.where_, c)
    }
    if looks {
      out.push((Cell({ entity: d.entity, id: set.of, }, d.column), d))
    }
  }
  out
}

///|
/// Whether a total counts the row, as it is in `cells`.
async fn Work::in_total(
  self : Work,
  d : @plan.DerivedPlan,
  of : String,
  key : @plan.RowKey,
  cells : @plan.Cells,
) -> Bool {
  guard d.by is Refers(column) && cells.get(column) == Some(Text(of)) else {
    return false
  }
  self.ask(() => {
    self.quietly(() => @eval.holds(d.where_, self.eyes(line=Kept(key, cells))))
  })
}

///|
/// Whether the row, as it is in `cells`, is one of the set the decision went by.
async fn Work::in_set(
  self : Work,
  one : BasisSet,
  key : @plan.RowKey,
  cells : @plan.Cells,
) -> Bool {
  self.ask(() => self.quietly(() => self.is_of_set(one, key, cells)))
}

///|
fn Work::is_of_set(
  self : Work,
  one : BasisSet,
  key : @plan.RowKey,
  cells : @plan.Cells,
) -> Bool raise @eval.Short {
  guard key.entity == one.set.entity &&
    cells.get(one.set.column) == Some(Text(one.set.of)) else {
    return false
  }
  let line = At::Kept(key, cells)
  let eyes = { ..self.eyes(host=line, event=self.start), line: Some(line), }
  !(one.except is Some((column, other)) &&
  eyes.read(line, column) == Text(other)) &&
  @eval.holds(one.where_, eyes)
}

///|
/// Reads what it takes to say of all these rows whether they are of a set the decision went by, for all of them
/// at once: another row may tell of each.
async fn Work::sets_ahead(
  self : Work,
  rows : Array[(@plan.RowKey, @plan.Cells)],
) -> Unit {
  guard self.ledger.sets is [_, ..] else { return }
  self.read_ahead(rows, row => {
    each_as_far(self.ledger.sets, one => {
      ignore(self.is_of_set(one, row.0, row.1))
    })
  })
}

///|
/// Which of the versions the decision has given are of a set it went by, by nothing but what it has given: over
/// the rows as it has found them, with those it hands over and all its versions. A total is as it was before them.
async fn Work::versions_fit(self : Work) -> Unit {
  let ledger = self.ledger
  guard ledger.sets is [_, ..] && self.versions is [_, ..] else { return }
  self.read_ahead(self.versions, v => ignore(self.store.before(v.row)))
  let then = self.store.now.copy()
  let rows = []
  for v in self.versions {
    guard self.ask(() => self.store.before(v.row)) is Some(row) else {
      continue
    }
    let cells = given_over(row.cells, v.cells, self.entity(v.row.entity))
    then.puts(v.row, Some({ ..row, cells, }))
    rows.push((v.row, cells))
  }
  let after = self.fork(then)
  let of_set = (row : (@plan.RowKey, @plan.Cells)) => {
    each_as_far(ledger.sets.mapi((i, one) => (i, one)), one => {
      if after.is_of_set(one.1, row.0, row.1) {
        ledger.given[(one.0, row.0)] = ()
      }
    })
  }
  after.read_ahead(rows, of_set)
  for row in rows {
    after.ask(() => after.quietly(() => of_set(row)))
  }
}

///|
/// The row with these cells written over it.
fn given_over(
  cells : @plan.Cells,
  given : @plan.Cells,
  entity : @plan.EntityPlan,
) -> @plan.Cells {
  let out = cells.copy()
  for column, value in given {
    out[column] = value
  }
  tails(entity, out)
  out
}

///|
/// Writes down since when a row is one of a set the decision went by, and since when each total of that set
/// counts it: a total that was asked for before that says nothing of it.
async fn Work::comes_among(
  self : Work,
  key : @plan.RowKey,
  was : @plan.Cells?,
  now : @plan.Cells?,
) -> Unit {
  let ledger = self.ledger
  guard ledger.sets is [_, ..] else { return }
  let by = match ledger.turn {
    Some(turn) => Some(turn.step.name)
    None if ledger.handing => None
    // No rule is left, and somebody is erased or was before.
    None => Some("the erasing")
  }
  let gave = ledger.turn.bind(turn => turn.gave.get(key))
  let only_given = by is None ||
    (
      gave is Some(gave) &&
      was is Some(was) &&
      now is Some(now) &&
      given_over(was, gave, self.entity(key.entity)) == now
    )
  if !only_given {
    ledger.wrote_at = Some(ledger.tick())
  }
  let set_of = Map([])
  for i, one in ledger.sets {
    guard one.set.entity == key.entity else { continue }
    set_of[one.set] = ()
    guard !one.ids.contains(key.id) else { continue }
    let there = now is Some(cells) && self.in_set(one, key, cells)
    if !there {
      ledger.joined.remove((i, key))
    } else if !(was is Some(cells) && self.in_set(one, key, cells)) {
      ledger.joined[(i, key)] = (ledger.tick(), by)
    }
  }
  for set, _ in set_of {
    for total in self.totals_of(set, None) {
      let (at, d) = total
      let there = now is Some(cells) && self.in_total(d, set.of, key, cells)
      if !there {
        ledger.counts.remove((at, key))
      } else if !(was is Some(cells) && self.in_total(d, set.of, key, cells)) {
        ledger.counts[(at, key)] = ledger.tick()
      }
    }
  }
}

///|
/// Whether something that refuses has asked for a total of the set after `tick`, and that total had
/// counted this row by then. `or_before`: it is enough that it had counted it when the decision was taken,
/// for then the row has gone out of it since.
async fn Work::counted_after(
  self : Work,
  set : Children,
  key : @plan.RowKey,
  tick : Int32,
  column? : String,
  or_before~ : Bool,
) -> Bool {
  let ledger = self.ledger
  let row = self.ask(() => self.store.get(key))
  for total in self.totals_of(set, column) {
    let (at, d) = total
    guard ledger.asked.get(at) is Some((asked, _)) && asked > tick else {
      continue
    }
    if row is Some(row) && self.in_total(d, set.of, key, row.cells) {
      if ledger.counts.get((at, key)) is Some(since) && since > asked {
        continue
      }
      return true
    }
    if or_before &&
      self.ask(() => self.store.before(key)) is Some(before) &&
      self.in_total(d, set.of, key, before.cells) {
      return true
    }
  }
  false
}

///|
/// Whether rules that refuse have gone through all rows of the set the decision went by, but for those that are
/// gone, and asked each for this column as it is now.
fn Work::gone_through(self : Work, one : BasisSet, column : String) -> Bool {
  let ledger = self.ledger
  one.ids
  .iter()
  .all(id => {
    let row : @plan.RowKey = { entity: one.set.entity, id, }
    let at = Place::Cell(row, column)
    self.store.now.get(row) is Some(None) ||
    (
      ledger.asked_each.get(at) is Some(asked) &&
      !(ledger.changed.get(at) is Some((changed, _)) && changed > asked)
    )
  })
}

///|
/// The decision has gone by what it has read, and then the dispatch has changed it itself. That is
/// right where something that refuses has asked for it once more after that, and `Broken` where
/// nothing has.
async fn Work::still_true(self : Work) -> Unit {
  let ledger = self.ledger
  let again = (at : Place, tick : Int32) => {
    ledger.asked.get(at) is Some((t, _)) && t > tick
  }
  let through : Map[(Int32, String), Bool] = Map([])
  for b in ledger.bases {
    guard b.why is None &&
      b.at is Cell(row, column) &&
      ledger.changed.get(b.at) is Some((tick, by)) &&
      self.ask(() => self.store.get(row)) is Some(now) &&
      now.cells.get(column) is Some(value) &&
      value != b.value else {
      continue
    }
    // Where it was read as one of a set, a check of that one row does not ask for the set again.
    let asked = match b.batch {
      None => again(b.at, tick)
      Some(set) =>
        ledger.sets
        .mapi((i, one) => (i, one))
        .iter()
        .any(x => {
          x.1.set == set &&
          x.1.ids.contains(row.id) &&
          through.get_or_init((x.0, column), () => {
            self.gone_through(x.1, column)
          })
        }) ||
        (
          row.entity == set.entity &&
          self.counted_after(set, row, tick, column~, or_before=true)
        )
    }
    guard !asked else { continue }
    let asks = match ledger.asked.get(b.at) {
      Some((t, what)) if t > tick && b.batch is Some(set) =>
        "; \{what} asks for that one row, and nothing for each of those it went by, which are all \{set.entity} of \{set.of}"
      Some((_, what)) => "; it was last asked for by \{what}, before that"
      None => "; nothing that refuses asks for it"
    }
    raise @run.Stop::Broken(
      "it went by \{b.at.text()}, and then \{by} has changed that\{asks}. Either let something that refuses ask for it after that (a check, a condition to enter a state, a rule), or, if it is the number from before that counts, say so with as_read and why",
    )
  }
  for i, one in ledger.sets {
    if one.why is Some(_) {
      continue
    }
    let set = one.set
    let ids = self.ask(() => self.store.children(set))
    for id in ids {
      let row : @plan.RowKey = { entity: set.entity, id, }
      guard !one.ids.contains(id) &&
        // By what the decision has given of it, it is one of them already.
        !ledger.given.contains((i, row)) &&
        self.ask(() => self.store.get(row)) is Some(now) &&
        self.in_set(one, row, now.cells) else {
        continue
      }
      // Whether it fits may hang on another row, which has been written since. Which one is not known: then
      // it is as if it had come in with the last of all.
      let since = match ledger.joined.get((i, row)) {
        Some((_, None)) => None
        Some((tick, Some(by))) => Some((tick, by))
        None => ledger.wrote_at.map(tick => (tick, "what followed"))
      }
      guard since is Some((tick, by)) &&
        !self.counted_after(set, row, tick, or_before=false) else {
        continue
      }
      let others = self
        .totals_of(set, None)
        .filter(total => again(total.0, tick))
        .map(total => total.0.text())
      let others = if others is [] {
        ""
      } else {
        " (\{others.join(", ")} was asked for, and has not counted that one)"
      }
      raise @run.Stop::Broken(
        "it went by all \{set.entity} of \{set.of}, and then \{by} has added \{id}; nothing counts them again after that\{others}: either let a check that refuses ask for a count of them, or, if that row is what the decision has just found room for, say so with may_grow and why",
      )
    }
  }
}

///|
/// Does it all, and in a test, unless it was opened otherwise, once more with whatever is in no order
/// the other way round: whether it comes to the same, or is refused with the same. Nothing is held for it
/// that is not held already, and nothing of it is kept.
async fn Work::through(self : Work, go : async (Work) -> Unit) -> Unit {
  guard self.dry is None && self.run.engine.both_ways else { return go(self) }
  let refused : @run.Stop? = try go(self) catch {
    @run.Stop::Refused(plan, at~, about~) =>
      Some(@run.Stop::Refused(plan, at~, about~))
    error => raise error
  } noraise {
    _ => None
  }
  // What it has come to is asked before the checks, so a refusal is told as what it is.
  let two = {
    ..self,
    store: self.store.anew(),
    queue: [],
    entered: [],
    made: Shared::new(),
    come_upon: [],
    origins: Map([]),
    swept: [],
    versions: [],
    layer: 0,
    ops: None,
    reached: Shared::new(),
    met: false,
    gated: 0,
    passed: [],
    ledger: Ledger::new(other_way=true),
  }
  // That the rows are the same is enough: the checks ask nothing else.
  let how = try {
    go(two)
    if refused is Some(_) {
      Some("it is not refused")
    } else {
      two.differs(self)
    }
  } catch {
    @run.Stop::Refused(plan, ..) =>
      if refused is Some(Refused(first, ..)) && first.code == plan.code {
        None
      } else {
        Some("it is refused with \{plan.code}")
      }
    @run.Stop::Broken(why) => Some("it stops: \{why}")
    error => raise error
  }
  if how is Some(how) {
    raise @run.Stop::Broken(
      "ORDER-SHOWS: the other way round it ends differently (\{how})",
    )
  }
  if refused is Some(refused) {
    raise refused
  }
}

///|
/// Where the rows are other than in `other`. New rows are only counted by what is in them: their ids
/// are others.
async fn Work::differs(self : Work, other : Work) -> String? {
  let keys : Map[@plan.RowKey, Unit] = Map([])
  for work in [self, other] {
    for key, _ in work.store.now {
      if !work.made.contains(key) {
        keys[key] = ()
      }
    }
  }
  for key, _ in keys {
    let mine = self.ask(() => self.store.get(key))
    let its = other.ask(() => other.store.get(key))
    match (mine, its) {
      (None, None) => ()
      (None, Some(_)) => return Some("there is no \{key.entity} \{key.id}")
      (Some(_), None) => return Some("there is one more \{key.entity}")
      (Some(mine), Some(its)) =>
        for column, value in its.cells {
          let value = other.but_new(value)
          let now = self.but_new(mine.cells.get(column).unwrap_or(Null))
          if value != now {
            return Some("\{key.entity} \{key.id}.\{column} is another")
          }
        }
    }
  }
  let new_ones = (work : Work) => {
    let out : Array[(String, @plan.Cells)] = []
    for key, _ in work.made {
      if work.store.now.get(key) is Some(Some(row)) {
        let cells : @plan.Cells = Map([])
        for column, value in row.cells {
          cells[column] = work.but_new(value)
        }
        out.push((key.entity, cells))
      }
    }
    out
  }
  let left = new_ones(other)
  for one in new_ones(self) {
    match left.search_by(x => x == one) {
      Some(i) => ignore(left.remove(i))
      None => return Some("it makes another \{one.0}")
    }
  }
  if left is [one, ..] {
    return Some("it makes one \{one.0} less")
  }
  None
}

///|
/// Where one rule is done twice for one row, whichever is first makes the new one, and each has an id of
/// its own for it. So here each is only a new row.
fn Work::but_new(self : Work, value : @plan.Value) -> @plan.Value {
  match value {
    Text(id) if self.made.keys().any(k => k.id == id) => Text("(a new row)")
    Many(all) => Many(all.map(v => self.but_new(v)))
    One(cells) => {
      let out : @plan.Cells = Map([])
      for name, v in cells {
        out[name] = self.but_new(v)
      }
      One(out)
    }
    v => v
  }
}
