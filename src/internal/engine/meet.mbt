///|
/// Whether it asks for this column of the line, or goes on from there.
fn asks_line(ast : @plan.Ast, column : String) -> Bool {
  let mut out = false
  ast.walk(x => {
    if x is Cell(Line, path) {
      let first = match path.hops {
        [hop, ..] => hop.via
        [] => path.column
      }
      if first == column {
        out = true
      }
    }
  })
  out
}

///|
/// This column of the row is written. The totals that go by it are written with it, whether they
/// come out different or not: which of two turns makes them differ may hang on who is first.
async fn Work::crosses(
  self : Work,
  turn : Turn,
  key : @plan.RowKey,
  column : String,
  real : Bool,
) -> Unit {
  self.in_the_line(turn, key, Some(column), real)
  for d in self.run.engine.index.sources.get(key.entity).unwrap_or([]) {
    let looks = match d.formula {
      Count => asks_line(d.where_, column)
      Sum(value) => asks_line(d.where_, column) || asks_line(value, column)
      _ => false
    }
    guard looks &&
      self.ask(() => self.store.get(key)) is Some(row) &&
      row.cells.get(d.by) is Some(Text(up)) else {
      continue
    }
    self.cross(
      turn,
      (Cell({ entity: d.entity, id: up, }, d.column), Some(key)),
      real,
      None,
    )
  }
}

///|
fn Work::cross(
  self : Work,
  turn : Turn,
  key : (Place, @plan.RowKey?),
  real : Bool,
  from : (Int32, Place?, Array[(Place, @plan.Ast)])?,
) -> Unit {
  let one = self.ledger.crossings.get_or_init(key, () => {
    at: key.0,
    turns: [],
    real: false,
    from: [],
  })
  if from is Some(from) {
    one.from.push(from)
  }
  if !one.turns.iter().any(t => t.n == turn.n) {
    one.turns.push(turn)
  }
  one.real = one.real || real
}

///|
/// The same for a column taken from the last or the first of several. Whoever touches one of those
/// that stand in the line has touched it, whichever of them is taken at this moment. `column` is
/// none where the row comes or goes.
async fn Work::in_the_line(
  self : Work,
  turn : Turn,
  key : @plan.RowKey,
  column : String?,
  real : Bool,
) -> Unit {
  for d in self.run.engine.index.sources.get(key.entity).unwrap_or([]) {
    let looks = match (d.formula, column) {
      (Latest(..) | Earliest(..), None) => true
      (Latest(value~, by~) | Earliest(value~, by~), Some(c)) =>
        asks_line(d.where_, c) || asks_line(value, c) || asks_line(by, c)
      _ => false
    }
    guard looks &&
      self.ask(() => self.store.get(key)) is Some(row) &&
      row.cells.get(d.by) is Some(Text(up)) else {
      continue
    }
    // The column that is being written may fit before or after. What else keeps the row out may
    // have been written by somebody who is neither before nor after: it is kept, and in the end
    // every value it has had is looked at.
    let out : Array[(Place, @plan.Ast)] = []
    let mut there = true
    for part in parts(d.where_) {
      if column is Some(c) && asks_line(part, c) {
        out.push((Cell(key, c), part))
        continue
      }
      let (yes, places) = self.weigh(() => {
        self.unwatched(() => {
          self.ask(() => @eval.holds(part, self.eyes(line=Row(key))))
        })
      })
      if yes {
        continue
      }
      if places.iter().all(at => self.steady(at)) {
        there = false
      } else if places is [one] {
        out.push((one, part))
      }
    }
    guard there else { continue }
    self.cross(
      turn,
      (Cell({ entity: d.entity, id: up, }, d.column), None),
      real,
      Some((turn.n, column.map(c => Place::Cell(key, c)), out)),
    )
  }
}

///|
/// Whether it has been another value at any time of the dispatch.
fn Ledger::ever_moved(self : Ledger, at : Place) -> Bool {
  self.turns.iter().any(t => t.wrote.contains(at) && !t.still.contains(at))
}

///|
/// Two turns in no order that have both written what a total goes by have both written the total.
async fn Work::share_crossings(self : Work) -> Unit {
  let ledger = self.ledger
  for ;; {
    let mut again = false
    for one in ledger.crossings.values().collect() {
      guard one.real else { continue }
      let turns = one.turns.filter(t => {
        one.from is [] ||
        one.from
        .iter()
        .any(x => {
          x.0 == t.n &&
          (match x.1 {
            None => true
            Some(at) => ledger.ever_moved(at)
          }) &&
          !x.2.iter().any(a => self.always_out(a.0, a.1))
        })
      })
      let mut loose = false
      for i, a in turns {
        for b in turns[i + 1:] {
          if !loose && !self.ordered(a, b) {
            loose = true
          }
        }
      }
      guard loose else { continue }
      for t in turns {
        if !t.wrote.contains(one.at) {
          t.wrote[one.at] = Adds
          if one.at is Cell(row, column) {
            self.crosses(t, row, column, true)
          }
          again = true
        }
      }
    }
    if !again {
      return
    }
  }
}

///|
/// A row with nothing but this in it.
priv struct Alone {
  column : String
  value : @plan.Value
}

///|
fn[T] Alone::no(_ : Alone) -> T raise @eval.Short {
  raise Wrong("it goes by more than one column")
}

///|
impl @eval.View for Alone with fn cell(self, row, path) {
  guard row is (Host | Line) && path.hops is [] && path.column == self.column else {
    self.no()
  }
  self.value
}

///|
impl @eval.View for Alone with fn id(self, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn my_id(self) {
  self.no()
}

///|
impl @eval.View for Alone with fn mine(self, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn claim(self, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn is_live(self, _, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn now(self) {
  self.no()
}

///|
impl @eval.View for Alone with fn digest(self, _, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn received(self) {
  self.no()
}

///|
impl @eval.View for Alone with fn setting(self, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn answer(self, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn newborn(self, _) {
  self.no()
}

///|
impl @eval.View for Alone with fn how_many(self, _) {
  self.no()
}

///|
/// Whether the condition, which asks nothing but this cell, holds for none of the values it has had
/// in this dispatch. Where several have added to it in no order, there would be others if they had
/// gone another way, and nobody can say.
fn Work::always_out(self : Work, at : Place, cond : @plan.Ast) -> Bool {
  if self.derived_at(at) is Some(_) {
    return false
  }
  guard at is Cell(_, column) else { return false }
  guard self.ledger.values.get(at) is Some(values) else { return true }
  let adding = self.ledger.turns.filter(t => {
    t.wrote.get(at) is Some(Adds) && !t.still.contains(at)
  })
  for i, a in adding {
    for b in adding[i + 1:] {
      if !self.ordered(a, b) {
        return false
      }
    }
  }
  values
  .iter()
  .all(value => {
    let view : Alone = { column, value, }
    (!@eval.holds(cond, view)) catch {
      _ => false
    }
  })
}

///|
/// `w` has removed this row, and this is a cell of it.
fn Ledger::went_unmet(
  self : Ledger,
  w : Turn,
  row : @plan.RowKey,
  at : Place,
) -> Bool {
  w.wrote.get(at) is Some(Gone) &&
  (match at {
    There(r) | Cell(r, _) => r == row
    Key(_, _, _) => false
  }) &&
  self.taken.iter().any(g => g.turn == w.n && g.row.key == row)
}

///|
/// `w` has written this. Whether `r` has asked for it, itself or when it looked at a whole set.
fn Work::did_ask(self : Work, w : Turn, r : Turn, at : Place) -> Bool {
  r.seen.contains(at) ||
  r.aside
  .iter()
  .any(x => {
    x.seen.contains(at) &&
    !x.out.iter().any(y => self.always_out(y.0, y.1)) &&
    !self.ledger.went_unmet(w, x.row, at)
  })
}

///|
/// Whether the row was never in the set, whoever had gone first.
fn Work::left_out_of(self : Work, turn : Turn) -> Bool {
  turn.out.iter().any(x => self.always_out(x.0, x.1))
}

///|
/// Where something has to be said so that one of the two is first.
fn how_to_say(a : Turn, b : Turn) -> String {
  let n = if a.path.length() < b.path.length() {
    a.path.length()
  } else {
    b.path.length()
  }
  for i in 0..<n {
    guard a.path[i] != b.path[i] else { continue }
    return match (a.path[i], b.path[i]) {
      (Nth(g, _, _), Nth(h, _, _)) if g == h =>
        "; to say which goes first, end the later one with .after_above()"
      (Nth(_, _, _), Nth(_, _, _)) =>
        "; to say which goes first, give the on(..) of one of them an after="
      (Pass(_, _), Pass(_, _)) =>
        "; to say which goes first, give the set an order="
      _ => "; to say which goes first, give the on(..) of one of them an after="
    }
  }
  ""
}

///|
fn Work::clash(
  self : Work,
  a : Turn,
  b : Turn,
  at : Place,
  how : String,
) -> @run.Stop {
  let two = if a.same_rule(b) {
    "\{a.label()} runs twice, for \{a.says()} and for \{b.says()}; neither"
  } else {
    "neither \{a.label()} nor \{b.label()}"
  }
  let or_else = if (
      a.wrote.get(at) is Some(Adds) || b.wrote.get(at) is Some(Adds)
    ) &&
    self.derived_at(at) is None &&
    at is Cell(_, _) {
    "; or let both only add and take away, and put what must hold in a check of the entity"
  } else {
    ""
  }
  Broken(
    "\{two} comes first, and \{how} \{at.text()}\{how_to_say(a, b)}\{or_else}",
  )
}

///|
/// Two turns in no order that meet in one place. Both adding to it, or both writing the same fixed
/// value, comes to the same whoever is first. Anything else is `Broken`: one writes and the other
/// writes, or one writes and the other asks.
async fn Work::order_matters(self : Work) -> Unit {
  self.share_crossings()
  let turns = self.ledger.turns
  let moved : Map[Place, Unit] = Map([])
  let writers : Map[Place, Array[Int32]] = Map([])
  let askers : Map[Place, Array[Int32]] = Map([])
  let note = (all : Map[Place, Array[Int32]], at : Place, n : Int32) => {
    let list = all.get_or_init(at, () => [])
    if list.last() != Some(n) {
      list.push(n)
    }
  }
  for t in turns {
    for at, _ in t.wrote {
      note(writers, at, t.n)
      if !t.still.contains(at) {
        moved[at] = ()
      }
    }
    for at, _ in t.seen {
      note(askers, at, t.n)
    }
    for x in t.aside {
      for at in x.seen {
        note(askers, at, t.n)
      }
    }
    if t.born_by is Some((at, _)) {
      note(askers, at, t.n)
    }
  }
  // Only those that meet at all are compared.
  let pairs : Map[(Int32, Int32), Unit] = Map([])
  let pair = (a : Int32, b : Int32) => {
    if a != b {
      pairs[if a < b { (a, b) } else { (b, a) }] = ()
    }
  }
  for at, all in writers {
    for i, a in all {
      for b in all[i + 1:] {
        if !(turns[a].wrote.get(at) is Some(Adds) &&
          turns[b].wrote.get(at) is Some(Adds)) {
          pair(a, b)
        }
      }
      for b in askers.get(at).unwrap_or([]) {
        pair(a, b)
      }
    }
  }
  for _, all in askers {
    // Those that would make the same row.
    let all = all.filter(n => turns[n].born_by is Some(_))
    for i, a in all {
      for b in all[i + 1:] {
        pair(a, b)
      }
    }
  }
  let pairs = pairs.keys().to_array()
  pairs.sort()
  for one in pairs {
    let (a, b) = (turns[one.0], turns[one.1])
    if self.ordered(a, b) {
      self.last_one_wins(a, b)
      continue
    }
    for at, x in a.wrote {
      guard b.wrote.get(at) is Some(y) &&
        self.derived_at(at) is None &&
        !(at is Key(_, _, _)) else {
        continue
      }
      match (x, y) {
        (Adds, Adds) => ()
        (Always(v), Always(w)) | (Moved(v), Moved(w)) if v == w => ()
        _ => raise self.clash(a, b, at, "both write")
      }
    }
    if a.born_by is Some((k, x)) &&
      b.born_by is Some((l, y)) &&
      k == l &&
      (x != y || a.asks_new || b.asks_new) &&
      (a.wrote.contains(k) || b.wrote.contains(k)) {
      raise self.clash(a, b, k, "each would make it its own way:")
    }
    self.one_asks(a, b, moved)
    self.one_asks(b, a, moved)
  }
  self.swept_in_turn()
  self.no_ties()
}

///|
fn Work::one_asks(
  self : Work,
  w : Turn,
  r : Turn,
  moved : Map[Place, Unit],
) -> Unit raise @run.Stop {
  for at, _ in w.wrote {
    guard moved.contains(at) &&
      self.did_ask(w, r, at) &&
      !self.left_out_of(r) &&
      !(r.passed_over is Some(row) && self.ledger.went_unmet(w, row, at)) else {
      continue
    }
    raise self.clash(w, r, at, "one changes, the other asks")
  }
  if r.born_by is Some((k, _)) &&
    w.wrote.contains(k) &&
    !(w.born_by is Some((j, _)) && j == k) {
    raise self.clash(w, r, k, "both make")
  }
}

///|
/// Two turns of one rule, one after the other: the second must not write a number of its own over
/// that of the first without having looked at it, or the first was done for nothing.
fn Work::last_one_wins(self : Work, a : Turn, b : Turn) -> Unit raise @run.Stop {
  guard a.same_rule(b) && !b.causes.contains(a.n) else { return }
  if a.born_by is Some((k, x)) &&
    b.born_by is Some((l, y)) &&
    k == l &&
    x != y &&
    a.first >= 0 &&
    !b.asks_new {
    raise Broken(
      "\{a.label()} runs for \{a.says()}, then for \{b.says()}; the first one makes \{k.text()}, and what the second one would start it with is lost. Start it the same way, and say the rest in then=",
    )
  }
  for at, x in a.wrote {
    guard b.wrote.get(at) is Some(y) && !(at is Key(_, _, _)) else { continue }
    let lost = match (x, y) {
      (Always(v), Always(w)) => v != w && !b.seen.contains(at)
      (_, Gone) => !b.seen.contains(at)
      (Adds | Moved(_), Always(_)) => false
      (Worked(v, _), Worked(w, _)) if v == w && b.by_host.contains(at) => false
      (_, Worked(_, itself)) => !itself && self.derived_at(at) is None
      _ => false
    }
    if lost {
      raise Broken(
        "\{a.label()} runs for \{a.says()}, then for \{b.says()}, and the second one overwrites \{at.text()} without looking at it: only the last would count. Add to it, take the latest, or go through one row only",
      )
    }
  }
}

///|
/// The turns that have made this row, or would have, had they come first.
fn Work::makers(self : Work, row : @plan.RowKey, made : Made) -> Array[Int32] {
  let out : Array[Int32] = []
  let turns = self.ledger.turns
  if made.causes.last() is Some(n) {
    out.push(n)
    if turns[n].born_by is Some((k, _)) && turns[n].born == Some(row) {
      for t in turns {
        if t.n != n && t.born_by is Some((j, _)) && j == k {
          out.push(t.n)
        }
      }
    }
  }
  out
}

///|
/// Which rows a set has is something that was asked as well.
async fn Work::swept_in_turn(self : Work) -> Unit {
  let ledger = self.ledger
  let turns = ledger.turns
  let had = ledger.turn
  ledger.turn = None
  defer {
    ledger.turn = had
  }
  for s in ledger.sweeps {
    let clash = (row : @plan.RowKey, n : Int32, how : String) => {
      let hint = if how == "removes" {
        ""
      } else if s.with_new is None {
        "say whether the new ones are meant too, or "
      } else {
        "with_new=true takes it along; write with_new=false if it is to be left, or "
      }
      @run.Stop::Broken(
        "neither \{s.turn.label()} nor \{turns[n].label()} comes first; one goes through the \{s.entity} of \{s.anchor}, the other \{how} \{row.id}: \{hint}say which goes first by ending the later one with .after_above()",
      )
    }
    let stand = s.turn.event.stand(self)
    let eyes = (row : @plan.RowKey) => {
      on(self.eyes(event=stand.event, was?=stand.was), {
        row: Row(row),
        newborn: false,
      })
    }
    // As if it stood there like this.
    let fits_as = async fn(row : @plan.RowKey, cells : @plan.Cells) -> Bool {
      let now = self.store.now.get(row)
      self.store.now[row] = Some({
        key: row,
        cells,
        version: 1,
        event: self.event,
      })
      defer (match now {
        Some(now) => self.store.now[row] = now
        None => self.store.now.remove(row)
      })
      self.unnoted(() => {
        self.unwatched(() => self.ask(() => @eval.holds(s.where_, eyes(row))))
      }) catch {
        _ => true
      }
    }
    if s.with_new != Some(false) {
      for row, made in self.made {
        guard row.entity == s.entity &&
          made.birth.get(s.within) == Some(Text(s.anchor)) &&
          self
          .makers(row, made)
          .iter()
          .find_first(n => !self.ordered(s.turn, turns[n]))
          is Some(n) else {
          continue
        }
        // One that was born fitting and has been changed since counts as well: whoever had gone
        // through the set in between would have met it.
        let now = self.store.now.get(row).unwrap_or(None)
        let took = s.had.contains(row) ||
          (
            made.at > s.at &&
            (
              (now is Some(now) && fits_as(row, now.cells)) ||
              fits_as(row, made.birth)
            )
          )
        if took {
          raise clash(row, n, "adds")
        }
      }
    }
    for g in ledger.taken {
      let key = g.row.key
      guard g.at < s.at &&
        g.turn >= 0 &&
        key.entity == s.entity &&
        g.row.cells.get(s.within) == Some(Text(s.anchor)) &&
        !self.ordered(s.turn, turns[g.turn]) else {
        continue
      }
      self.store.now[key] = Some(g.row)
      let met = self.would_have_met(s, key, eyes(key))
      self.store.now[key] = None
      if met {
        raise clash(key, g.turn, "removes")
      }
    }
  }
}

///|
/// A row that was removed before the set was gone through, by somebody who is neither before nor
/// after: whether it would have been met the other way round.
async fn Work::would_have_met(
  self : Work,
  s : Sweep,
  row : @plan.RowKey,
  eyes : Eyes,
) -> Bool {
  let places : Array[Place] = []
  let mut fits = true
  for part in parts(s.where_) {
    let (yes, seen) = self.weigh(() => {
      self.unwatched(() => self.ask(() => @eval.holds(part, eyes)))
    }) catch {
      _ => return true
    }
    if !yes {
      if seen.iter().all(at => self.steady(at)) ||
        (seen is [one] && self.always_out(one, part)) {
        return false
      }
      fits = false
    }
    places.append(seen)
  }
  fits ||
  self.ledger.turns
  .iter()
  .any(t => {
    !self.ordered(t, s.turn) &&
    places
    .iter()
    .any(at => {
      at is Cell(r, _) &&
      r == row &&
      self.ledger.values.contains(at) &&
      t.wrote.get(at) is Some(how) &&
      !(how is Gone) &&
      !t.still.contains(at)
    })
  })
}

///|
/// Whether nothing says which of two rows of this dispatch was made first.
fn Work::unsaid(self : Work, a : @plan.RowKey, b : @plan.RowKey) -> Bool {
  guard self.made.get(a) is Some(p) && self.made.get(b) is Some(q) else {
    return false
  }
  let after = (p : Array[Int32], q : Array[Int32]) => {
    q.length() > p.length() && p.iter().all(x => q.contains(x))
  }
  !after(p.causes, q.causes) &&
  !after(q.causes, p.causes) &&
  !self.said(p.path, q.path, true)
}

///|
/// How the rows stand in the line a column is taken from: the order, the row, and the value.
async fn Work::line(
  self : Work,
  d : @plan.DerivedPlan,
  host : String,
) -> Array[(@plan.Value, @plan.RowKey, @plan.Value)] {
  let out = []
  let ids = self.ask(() => {
    self.store.children({ entity: d.source, column: d.by, of: host, })
  })
  for id in ids {
    let row : @plan.RowKey = { entity: d.source, id, }
    if self.place_in_line(d, Row(row)) is Some((by, value)) {
      out.push((by, row, value))
    }
  }
  out
}

///|
/// Where one row stands, and what would be taken from it. None where it is not in the line.
async fn Work::place_in_line(
  self : Work,
  d : @plan.DerivedPlan,
  row : At,
) -> (@plan.Value, @plan.Value)? {
  let (value, by) = match d.formula {
    Latest(value~, by~) | Earliest(value~, by~) => (value, by)
    _ => return None
  }
  let eyes = { ..self.eyes(line=row), whole: true, }
  self.unwatched(() => {
    self.ask(() => {
      guard @eval.holds(d.where_, eyes) else { return None }
      match @eval.value(by, eyes) {
        Null | Gone => None
        at => Some((at, @eval.value(value, eyes)))
      }
    })
  })
}

///|
fn first_ones(
  d : @plan.DerivedPlan,
  rows : Array[(@plan.Value, @plan.RowKey, @plan.Value)],
) -> Array[(@plan.Value, @plan.RowKey, @plan.Value)] {
  rows.filter(x => {
    rows
    .iter()
    .all(y => {
      let c = @eval.compare(y.0, x.0) catch { _ => 0 }
      if d.formula is Latest(..) {
        c <= 0
      } else {
        c >= 0
      }
    })
  })
}

///|
/// Several rows made here stand first, they would give different values, and nobody has said which
/// of them was made first: so nobody can say which is taken.
fn Work::split(
  self : Work,
  d : @plan.DerivedPlan,
  rows : Array[(@plan.Value, @plan.RowKey, @plan.Value)],
) -> Unit raise @run.Stop {
  let by = match d.formula {
    Latest(by~, ..) | Earliest(by~, ..) => by
    _ => return
  }
  // Counted numbers: which of two in no order has got the greater one says nothing.
  let counted = match self.program().limits_of(d.source) {
    Some(limits) => limits.sequences.iter().any(s => asks_line(by, s.0))
    None => false
  }
  for x in first_ones(d, rows) {
    for y in rows {
      guard x.1 != y.1 &&
        (x.0 == y.0 || counted) &&
        x.2 != y.2 &&
        (
          self.unsaid(x.1, y.1) ||
          // Of two the decision has handed over the place in its list would tell, which nobody has
          // written down as an order.
          (
            x.0 == y.0 &&
            self.made.get(x.1) is Some({ causes: [], .. }) &&
            self.made.get(y.1) is Some({ causes: [], .. })
          )
        ) else {
        continue
      }
      raise Broken(
        "\{d.entity}.\{d.column}: \{x.1.id} and \{y.1.id} are both the \{if d.formula is Latest(..) { "latest" } else { "earliest" }}, made by this dispatch, and differ: nothing says which of the two counts",
      )
    }
  }
}

///|
/// The columns taken from one of several rows, wherever this dispatch has made one of those.
async fn Work::no_ties(self : Work) -> Unit {
  for _, all in self.run.engine.index.sources {
    for d in all {
      guard d.formula is (Latest(..) | Earliest(..)) else { continue }
      let by = match d.formula {
        Latest(by~, ..) | Earliest(by~, ..) => by
        _ => continue
      }
      let hosts : Map[String, Unit] = Map([])
      for row, made in self.made {
        if row.entity == d.source && made.birth.get(d.by) is Some(Text(up)) {
          hosts[up] = ()
        }
      }
      for host, _ in hosts {
        let rows = self.unnoted(() => self.line(d, host))
        // The decision has gone by this column, and has put two rows there that both stand first:
        // most likely it has numbered both as the next one.
        let at = Place::Cell({ entity: d.entity, id: host, }, d.column)
        if self.ledger.bases.iter().any(b => b.at == at) && !self.by_time(d, by) {
          for x in first_ones(d, rows) {
            for y in rows {
              if x.1 != y.1 &&
                x.0 == y.0 &&
                self.made.contains(x.1) &&
                self.made.contains(y.1) {
                raise @run.Stop::Broken(
                  "it went by \{at.text()}, and \{x.1.id} and \{y.1.id}, made because of it, are both the \{if d.formula is Latest(..) { "latest" } else { "earliest" }}",
                )
              }
            }
          }
        }
        self.split(d, rows)
      }
    }
  }
}

///|
/// Whether the order is a moment: all rows of one dispatch are born at the same one.
fn Work::by_time(self : Work, d : @plan.DerivedPlan, by : @plan.Ast) -> Bool {
  let mut out = false
  guard self.program().entity(d.source) is Some(source) else { return false }
  by.walk(x => {
    if x is Cell(Line, { hops: [], column, .. }) &&
      source.column(column) is Some(c) &&
      c.ty.bare() is Time {
      out = true
    }
  })
  out
}

///|
/// Two rows of a set that stand at the same place of its order, made here by two turns in no order:
/// only the ids would tell which comes first, and which has got the lesser one hangs on who was
/// first.
async fn Work::no_equals(
  self : Work,
  entity : String,
  by : Array[(String, Bool)],
  ids : Array[String],
  rule : String,
) -> Unit {
  let made = ids.filter(id => self.made.contains({ entity, id, }))
  for i, a in made {
    for b in made[i + 1:] {
      guard self.unsaid({ entity, id: a, }, { entity, id: b, }) else {
        continue
      }
      let same = self.unnoted(() => {
        self.unwatched(() => {
          self.ask(() => {
            let eyes = self.eyes()
            by
            .iter()
            .all(o => {
              eyes.read(Row({ entity, id: a, }), o.0) ==
              eyes.read(Row({ entity, id: b, }), o.0)
            })
          })
        })
      })
      if same {
        raise @run.Stop::Broken(
          "\{rule} goes through \{a} and \{b} by \{by.map(o => o.0).join(", ")}, where the two are equal; both were made by this dispatch, and nothing says which was made first: add a column to the order that tells them apart, or say which of the two steps goes first by ending the later one with .after_above()",
        )
      }
    }
  }
}
