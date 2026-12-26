// The rows a dispatch has changed so far, and where they stand in the lines a column is taken from.

///|
/// Every row the dispatch has changed, put there or taken away, in the order it came to them.
priv struct Touched {
  rows : Map[@plan.RowKey, @plan.Stored?]
  /// Of each line, by the place of the column and the host, those of these rows that stand in it. None where
  /// that is not kept: then all of the line has to be looked at.
  mut lines : @hashmap.HashMap[(Int32, String), @sorted_set.SortedSet[Stood]]?
  /// Up to where all that the database has of a line is among these rows. It never becomes less.
  mut passed : @hashmap.HashMap[(Int32, String), (Array[String], Int32)]
}

///|
/// Where a row stands in a line: what it goes by, and then the id.
#derive(Eq)
priv struct Stood {
  at : Int64
  id : String
}

///|
impl Compare for Stood with fn compare(self, other) {
  match self.at.compare(other.at) {
    0 =>
      @eval.compare(Text(self.id), Text(other.id)) catch {
        _ => self.id.compare(other.id)
      }
    order => order
  }
}

///|
fn Touched::new() -> Touched {
  {
    rows: Map([]),
    lines: Some(@hashmap.HashMap::empty()),
    passed: @hashmap.HashMap::empty(),
  }
}

///|
/// What is changed in the one does not change the other.
fn Touched::copy(self : Touched) -> Touched {
  { rows: self.rows.copy(), lines: self.lines, passed: self.passed, }
}

///|
fn Touched::get(self : Touched, row : @plan.RowKey) -> @plan.Stored?? {
  self.rows.get(row)
}

///|
fn Touched::contains(self : Touched, row : @plan.RowKey) -> Bool {
  self.rows.contains(row)
}

///|
fn Touched::is_empty(self : Touched) -> Bool {
  self.rows.is_empty()
}

///|
fn Touched::keys(self : Touched) -> Iter[@plan.RowKey] {
  self.rows.keys()
}

///|
fn Touched::iter(self : Touched) -> Iter[(@plan.RowKey, @plan.Stored?)] {
  self.rows.iter()
}

///|
fn Touched::iter2(self : Touched) -> Iter2[@plan.RowKey, @plan.Stored?] {
  self.rows.iter2()
}

///|
/// Where it stands is not said, so from here on no line is kept.
fn Touched::puts(
  self : Touched,
  row : @plan.RowKey,
  is_now : @plan.Stored?,
) -> Unit {
  self.rows[row] = is_now
  self.lines = None
}

///|
/// From here on the row is this, or is gone. Every change of a row goes by here.
fn Work::puts(self : Work, key : @plan.RowKey, row : @plan.Stored?) -> Unit {
  let now = self.store.now
  if now.lines is Some(lines) &&
    self.run.engine.index.lines.get(key.entity) is Some(all) {
    let was = now.get(key).unwrap_or(None)
    now.lines = Some(self.moved(all, was, row, lines)) catch {
      // Whoever looks at the line is told what is wrong with it.
      _ => None
    }
  }
  now.rows[key] = row
  if row is Some(row) {
    self.turning_as.has(self.program(), key, Some(row.cells))
  }
}

///|
/// The lines, once a row that was this is that.
fn Work::moved(
  self : Work,
  all : Array[(Int32, @plan.DerivedPlan)],
  was : @plan.Stored?,
  row : @plan.Stored?,
  lines : @hashmap.HashMap[(Int32, String), @sorted_set.SortedSet[Stood]],
) -> @hashmap.HashMap[(Int32, String), @sorted_set.SortedSet[Stood]] raise @eval.Short {
  let mut lines = lines
  for one in all {
    let (place, d) = one
    if was is Some(was) && self.stands(d, was) is Some((host, stood)) {
      let others = lines.get((place, host)).unwrap_or(@sorted_set.empty())
      lines = lines.insert((place, host), others.remove(stood))
    }
    if row is Some(row) && self.stands(d, row) is Some((host, stood)) {
      let others = lines.get((place, host)).unwrap_or(@sorted_set.empty())
      lines = lines.insert((place, host), others.insert(stood))
    }
  }
  lines
}

///|
/// The host in whose line the row stands, and where, as `@derive.pick` has it. Its own cells tell that: see
/// `@land.line_in_sql`.
fn Work::stands(
  self : Work,
  d : @plan.DerivedPlan,
  row : @plan.Stored,
) -> (String, Stood)? raise @eval.Short {
  guard row.cells.get(d.by) is Some(Text(host)) &&
    d.formula is (Latest(by~, ..) | Earliest(by~, ..)) else {
    return None
  }
  let eyes = self.eyes(line=Kept(row.key, row.cells))
  guard @eval.holds(d.where_, eyes) else { return None }
  match @eval.value(by, eyes) {
    Int(at) => Some((host, { at, id: row.key.id, }))
    Null | Gone => None
    _ =>
      raise Wrong("\{d.source} stands in line by something else than a number")
  }
}

///|
/// Of those a column is taken from, enough to tell which it is: of the rows the dispatch has touched the one
/// that stands first, and of the others the one that does. A new row the database cannot bring. Where the
/// order cannot be told to the database, all.
fn Work::first_in_line(
  self : Work,
  d : @plan.DerivedPlan,
  host : String,
) -> Array[String] raise @eval.Short {
  let store = self.store
  guard self.run.engine.index.lines.get(d.source) is Some(all) &&
    all.iter().find_first(x => x.1.entity == d.entity && x.1.column == d.column)
    is Some((place, _)) &&
    store.now.lines is Some(lines) else {
    return store.in_line(d, host)
  }
  let at = (place, host)
  let set : Children = { entity: d.source, column: d.by, of: host, }
  let (ids, all_there) = match store.sets.get(set) {
    Some(ids) => (self.as_they_stand(at, d, ids), true)
    None =>
      match store.firsts.get(at) {
        Some((many, ids)) => (ids, ids.length() != many)
        // No row of the database points at one that this dispatch has made.
        None if self.made.contains({ entity: d.entity, id: host, }) => {
          store.lacks.firsts[at] = 1
          raise NotRead(Host, [])
        }
        // It says what is lacking.
        None => return store.in_line(d, host)
      }
  }
  let mut nth = match store.now.passed.get(at) {
    Some((of, nth)) if physical_equal(of, ids) => nth
    _ => 0
  }
  while ids.get(nth) is Some(id) &&
        store.now.contains({ entity: d.source, id, }) {
    nth += 1
  }
  store.now.passed = store.now.passed.insert(at, (ids, nth))
  let out = []
  match ids.get(nth) {
    Some(id) => out.push(id)
    None => if !all_there { return store.in_line(d, host) }
  }
  if lines.get(at) is Some(stood) {
    let first = if d.formula is Latest(..) {
      stood.max_option()
    } else {
      stood.min_option()
    }
    if first is Some(first) {
      out.push(first.id)
    }
  }
  out
}

///|
/// Those that point at the host as the database has them, and stand in the line, the first of all first.
fn Work::as_they_stand(
  self : Work,
  at : (Int32, String),
  d : @plan.DerivedPlan,
  ids : Array[String],
) -> Array[String] raise @eval.Short {
  let store = self.store
  if store.ordered.get(at) is Some((of, sorted)) && physical_equal(of, ids) {
    return sorted
  }
  let mut whole = true
  let stood = []
  for id in ids {
    let key : @plan.RowKey = { entity: d.source, id, }
    let row = if store.now.contains(key) {
      match store.base.get(key) {
        Some(row) => row
        // It is not asked for here. Where it is, nothing may be left out.
        None => {
          whole = false
          continue
        }
      }
    } else {
      store.before(key)
    }
    if row is Some(row) && self.stands(d, row) is Some((_, one)) {
      stood.push(one)
    }
  }
  stood.sort()
  if d.formula is Latest(..) {
    stood.rev_in_place()
  }
  let sorted = stood.map(one => one.id)
  if whole {
    store.ordered[at] = (ids, sorted)
  }
  sorted
}
