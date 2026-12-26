///|
/// Whether a condition bounds anything. That two totals are equal says only that the books are
/// even: both may be too large or too small.
fn Work::bounds(self : Work, entity : String, part : @plan.Ast) -> Bool {
  guard part is Apply(Equal, _) else { return true }
  let mut totals = 0
  let mut other = false
  part.walk(x => {
    if x is Cell(Host, { hops: [], column, .. }) {
      if self.run.engine.index.derived.get((entity, column))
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
/// The columns that count or add up the rows of a set, on the row it belongs to; those that go by
/// this column of its rows, where one is given.
fn Work::counted(self : Work, set : Children, column : String?) -> Array[Place] {
  let out : Array[Place] = []
  for d in self.run.engine.index.sources.get(set.entity).unwrap_or([]) {
    guard d.by == set.column else { continue }
    let looks = match column {
      None => true
      Some(c) =>
        asks_line(d.where_, c) ||
        (match d.formula {
          Sum(value) => asks_line(value, c)
          Latest(value~, by~) | Earliest(value~, by~) =>
            asks_line(value, c) || asks_line(by, c)
          _ => false
        })
    }
    if looks {
      out.push(Cell({ entity: d.entity, id: set.of, }, d.column))
    }
  }
  out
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
        (
          ledger.asked_all.get(b.at) is Some((t, within)) &&
          t > tick &&
          within == set.column
        ) ||
        (
          row.entity == set.entity &&
          self.counted(set, Some(column)).iter().any(at => again(at, tick))
        )
    }
    guard !asked else { continue }
    let asks = match ledger.asked.get(b.at) {
      Some((t, what)) if t > tick && b.batch is Some(set) =>
        "; \{what} asks for that one row only, and it went by all \{set.entity} of \{set.of}"
      Some((_, what)) => "; it was last asked for by \{what}, before that"
      None => "; nothing that refuses asks for it"
    }
    raise @run.Stop::Broken(
      "it went by \{b.at.text()}, and then \{by} has changed that\{asks}. Either let something that refuses ask for it after that (a check, a condition to enter a state, a rule), or, if it is the number from before that counts, say so with as_read and why",
    )
  }
  for one in ledger.sets {
    if one.why is Some(_) {
      continue
    }
    let set = one.set
    let counted = self.counted(set, None)
    let ids = self.ask(() => self.store.children(set))
    for id in ids {
      let row : @plan.RowKey = { entity: set.entity, id, }
      guard !one.ids.contains(id) &&
        self.made.get(row) is Some(made) &&
        made.causes.last() is Some(n) &&
        !counted.iter().any(at => again(at, made.at)) else {
        continue
      }
      let line = At::Row(row)
      let eyes = { ..self.eyes(host=line, event=self.start), line: Some(line), }
      let fits = self.ask(() => {
        self.quietly(() => {
          !(one.except is Some((column, other)) &&
          eyes.read(line, column) == Text(other)) &&
          @eval.holds(one.where_, eyes)
        })
      })
      guard fits else { continue }
      raise @run.Stop::Broken(
        "it went by all \{set.entity} of \{set.of}, and then \{ledger.turns[n].label()} has added \{id}; nothing counts them again after that: either let a check that refuses ask for a count of them, or, if that row is what the decision has just found room for, say so with may_grow and why",
      )
    }
  }
}

///|
/// Does it all, and then, where that can tell anything, once more in another way: whether it comes
/// to the same. Nothing is held for it that is not held already, and nothing of it is kept.
async fn Work::through(self : Work, go : async (Work) -> Unit) -> Unit {
  let run = self.run
  let (ids, draws) = (run.ids, run.draws)
  let numbers = run.numbers.map(n => n.used)
  go(self)
  guard self.dry is None else { return }
  let ledger = self.ledger
  let any_way = ledger.any_way.keys().collect()
  let layered = run.engine.layered
  guard !layered || run.engine.twice else { return }
  guard layered || any_way is [_, ..] || ledger.brothers else { return }
  // What it has come to is asked before the checks, so a refusal is told as what it is.
  let after = (run.ids, run.draws, run.numbers.map(n => n.used))
  let once_more = async fn(other : Ledger) -> (Work, String?) {
    run.ids = ids
    run.draws = draws
    for i, one in run.numbers {
      one.used = numbers.get(i).unwrap_or(false)
    }
    defer {
      run.ids = after.0
      run.draws = after.1
      for i, one in run.numbers {
        one.used = after.2.get(i).unwrap_or(false)
      }
    }
    let two = {
      ..self,
      store: self.store.anew(),
      queue: [],
      entered: [],
      made: Map([]),
      come_upon: [],
      origins: Map([]),
      swept: [],
      versions: [],
      deep: 0,
      ops: None,
      reached: Map([]),
      met: false,
      gated: 0,
      ledger: other,
    }
    let stops = try {
      go(two)
      // In layers it is enough that the rows are the same: the checks ask nothing else.
      if !layered {
        two.close()
      }
      None
    } catch {
      @run.Stop::Refused(plan, ..) => Some("it is refused with \{plan.code}")
      @run.Stop::Broken(why) => Some("it stops: \{why}")
      error => raise error
    }
    (two, stops)
  }
  if layered {
    let (two, stops) = once_more(Ledger::new(other_way=true))
    let how = match stops {
      Some(_) => stops
      None => two.differs(self, ids=false)
    }
    if how is Some(how) {
      raise @run.Stop::Broken(
        "ORDER-SHOWS: the other way round it ends differently (\{how})",
      )
    }
    return
  }
  if any_way is [_, ..] {
    let (two, stops) = once_more(Ledger::new(other_way=true))
    let how = match stops {
      Some(_) => stops
      None => two.differs(self, ids=false)
    }
    if how is Some(how) {
      raise @run.Stop::Broken(
        "\{any_way.join(", ")} is said to go through its rows in any order, and yet the other way round it ends differently (\{how}): write which goes first, order=",
      )
    }
  }
  if ledger.brothers {
    let (two, stops) = once_more(Ledger::new(second_look=true))
    let how = match stops {
      Some(_) => stops
      None => two.differs(self, ids=true)
    }
    if how is Some(how) && !two.ledger.missed.is_empty() {
      raise @run.Stop::Broken(
        "\{two.ledger.missed.keys().collect().join("; ")}: the first of several sees them all. One at a time it would end differently (\{how}). If all of them together is what you mean, end that step with .counts_all(why=..); if not, let the decision work it out, or ask for one at a time",
      )
    }
  }
}

///|
/// Where the rows are other than in `other`. `ids`: new rows have the same ids in both; else they are
/// only counted by what is in them.
async fn Work::differs(self : Work, other : Work, ids~ : Bool) -> String? {
  let plain = (work : Work, value : @plan.Value) => {
    if ids {
      value
    } else {
      work.but_new(value)
    }
  }
  let keys : Map[@plan.RowKey, Unit] = Map([])
  for work in [self, other] {
    for key, _ in work.store.now {
      if ids || !work.made.contains(key) {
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
          let value = plain(other, value)
          let now = plain(self, mine.cells.get(column).unwrap_or(Null))
          if value != now {
            return Some("\{key.entity} \{key.id}.\{column} is another")
          }
        }
    }
  }
  if !ids {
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
  }
  None
}

///|
/// The ids of new rows are others when they are made in another order: here each is only a new one.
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
