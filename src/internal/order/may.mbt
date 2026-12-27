// What a rule may do, told from its declaration: the places it may ask for and those it may write,
// whether its conditions hold this time or not. Of what stands in the rows only that is gone by which
// cannot be another when its turn comes: the columns that never change, and the states that nobody
// before it moves on.

///|
#derive(Eq)
pub(all) enum Act {
  Adds
  /// A value that is the same for all in the dispatch.
  Same(@plan.Ast)
  Sets
  Moves(String, String)
  Goes
  /// A row that may come to be; with `true`, the one with its key would be taken where there is one.
  Makes(Bool)
  /// There is a row with this key, and it is taken; if there were none, one would be made.
  Takes
  /// Nothing is written: who is among them tells what becomes of the others.
  Counts
  /// A row that is there comes to have this key, or has it no longer.
  Rekeys
}

///|
/// Whether anything is another afterwards.
pub fn Act::changes(self : Act) -> Bool {
  !(self is (Counts | Takes))
}

///|
/// One of them: of which host it is done, and by which arm.
pub(all) struct Does {
  act : Act
  row : @plan.RowKey?
  arm : Array[@plan.EffectPlan]
}

///|
/// Who has a key once somebody has changed who has it.
#derive(Eq)
pub(all) enum Taker {
  Nobody
  This(@plan.RowKey)
}

///|
/// Which row has the key after this. The row it is done of is not always the one whose key it is: where a row
/// is removed, those that go along leave theirs too. But whoever goes leaves it, and does not take it.
pub fn Does::takes_it(self : Does) -> Taker {
  if self.arm.iter().any(e => e is Remove) {
    Nobody
  } else {
    match self.row {
      Some(row) => This(row)
      None => This({ entity: "", id: ANY, })
    }
  }
}

///|
/// What a cell holds when the turn of the one that looks has come, as far as that is told before anything is
/// done. It is good for two things, and not every value is good for both:
///
/// * `names`: which row, which key or which group it is. With other rows that may be another one, and then the
///   two do not meet indeed.
/// * `rules_out`: that a condition does not hold, or that a row does not count, and so that two do not meet
///   though they are about one row. Whether an order has to be said is told from the declarations and must not
///   hang on the numbers there happen to be; so it is only what `Guess::lasts` lets through.
///
/// A row that is there and one that is still to be made are asked alike.
#derive(Eq)
pub(all) struct Holding {
  value : @plan.Value
  lasts : Bool
}

///|
/// Which row, which key or which group it is.
pub fn Holding::names(self : Holding) -> @plan.Value {
  self.value
}

///|
/// What may be gone by to say that two do not meet.
fn Holding::rules_out(self : Holding) -> @plan.Value? {
  if self.lasts {
    Some(self.value)
  } else {
    None
  }
}

///|
/// The cells by which it is told which row, which key or which group it is.
pub fn names_of(cells : Map[String, Holding]) -> @plan.Cells {
  let out : @plan.Cells = Map([])
  for column, told in cells {
    out[column] = told.names()
  }
  out
}

///|
/// A row that may come to be in this layer, which piece makes it, and what is known of it.
#derive(Eq)
pub(all) struct Coming {
  piece : Int32
  /// Whoever makes it is said to come before the one that looks.
  said : Bool
  row : @plan.RowKey
  /// As it is born.
  cells : Map[String, Holding]
  /// As it may be once whoever makes it has had its turn: a rule that makes sure of a row goes on with it, and
  /// nobody of whom nothing is said sees what it is in between.
  left : Array[Map[String, Holding]]
  keys : Array[Place]
  /// The ways in which it may come about, each told by the pieces that have to have had their turns for it: each has
  /// made a row out of what the one before it has made, and the last one makes this. Each has its turn once, and is
  /// among them once.
  ways : Array[Array[Int32]]
  /// Which arm and which effect of it that is.
  by : String
}

///|
/// What the rows have in common that one effect makes out of others that are new themselves, once there are too
/// many ways for them to come about. It only becomes less.
pub type Crowds = Map[String, Map[String, Holding]]

///|
/// What a place is asked for, all that asks for it taken together.
pub(all) struct Use {
  /// It is in what tells which row, key or set the rule is about.
  finds : Bool
  /// It tells of the very row it is of whether the arms from this one on are done to it.
  decides : Int32?
  /// It is asked for anything else: a value, another row, which row comes first.
  more : Bool
}

///|
/// For what it is asked just now.
pub(all) enum Purpose {
  Finding
  Deciding(@plan.RowKey, Int32)
  Working
}

///|
pub(all) struct May {
  asks : Map[Place, Use]
  /// What it is told by which of several has its turn first. That is told when the layer begins, before
  /// anybody has done anything, and so it is not among what it asks for in its turn.
  turns : Map[Place, Unit]
  does : Map[Place, Array[Does]]
  /// Those of them of which it cannot be told which row it is.
  any_asks : Array[Place]
  any_does : Array[Place]
  /// Of a set, what each of its rows may ask for and do.
  each : Array[May]
  /// The rows it may make.
  came : Array[Coming]
  /// Which of these are this row.
  made : Map[@plan.RowKey, Array[Int32]]
  /// The ways of these, where a row has been told more than once.
  told : Map[Int32, Map[Array[Int32], Unit]]
  /// What it may write into a cell of a row that is not there yet; `None` where that cannot be told.
  gives : Map[Place, Array[Holding?]]
  /// It could not be looked through: it has to stop by itself when its turn comes.
  lost : Bool
  /// Which row or key it is about, or of which row the set is; none where that cannot be told.
  mut about : Place?
  mut host : @plan.RowKey?
  /// The key it finds its row by, where it does. Whichever row that is, it has this key when it is found.
  mut key : Place?
  mut purpose : Purpose
}

///|
pub fn May::new() -> May {
  {
    asks: Map([]),
    turns: Map([]),
    does: Map([]),
    any_asks: [],
    any_does: [],
    each: [],
    came: [],
    made: Map([]),
    told: Map([]),
    gives: Map([]),
    lost: false,
    about: None,
    host: None,
    key: None,
    purpose: Finding,
  }
}

///|
fn May::ask(self : May, at : Place) -> Unit {
  self.ask_for(
    at,
    match self.purpose {
      Finding => { finds: true, decides: None, more: false, }
      Deciding(row, arm) if at_row(at, Some(row)) =>
        { finds: false, decides: Some(arm), more: false, }
      _ => { finds: false, decides: None, more: true, }
    },
  )
}

///|
/// The row it is about is asked for.
fn May::ask_host(self : May, row : @plan.RowKey) -> Unit {
  self.ask_for(There(row), { finds: false, decides: Some(0), more: false, })
}

///|
fn May::ask_for(self : May, at : Place, use_ : Use) -> Unit {
  match self.asks.get(at) {
    Some(before) =>
      self.asks[at] = {
        finds: before.finds || use_.finds,
        decides: match (before.decides, use_.decides) {
          (Some(i), Some(j)) => Some(if i < j { i } else { j })
          (i, None) | (None, i) => i
        },
        more: before.more || use_.more,
      }
    None => {
      self.asks[at] = use_
      if at.any() {
        self.any_asks.push(at)
      }
    }
  }
}

///|
fn May::does_(self : May, at : Place, does : Does) -> Unit {
  if self.does.get(at) is Some(all) {
    all.push(does)
  } else {
    self.does[at] = [does]
    if at.any() {
      self.any_does.push(at)
    }
  }
}

///|
fn May::with_(self : May, other : May) -> Unit {
  for at, use_ in other.asks {
    self.ask_for(at, use_)
  }
  for at, all in other.does {
    for one in all {
      self.does_(at, one)
    }
  }
  for one in other.came {
    self.comes(one)
  }
  for at, all in other.gives {
    for value in all {
      self.gives_(at, value)
    }
  }
}

///|
fn May::comes(self : May, one : Coming) -> Unit {
  let made = self.made.get_or_init(one.row, () => [])
  let mut ways = one.ways.copy()
  // Several of a set, several that it may find, or one row in several states may have come to the same.
  for i in made {
    let other = self.came[i]
    guard other.cells == one.cells else { continue }
    let told = self.told.get_or_init(i, () => {
      Map::from_iter(other.ways.iter().map(way => (way, ())))
    })
    ways = ways.filter(way => !told.contains(way))
  }
  guard ways is [_, ..] else { return }
  match
    made
    .iter()
    .find_first(i => {
      let other = self.came[i]
      other.by == one.by &&
      other.is_made_of_new() == one.is_made_of_new() &&
      other.cells == one.cells &&
      other.left == one.left &&
      other.keys == one.keys
    }) {
    Some(i) => {
      self.came[i].ways.append(ways)
      if self.told.get(i) is Some(told) {
        ways.each(way => told[way] = ())
      }
    }
    None => {
      made.push(self.came.length())
      self.came.push({ ..one, ways, })
    }
  }
}

///|
/// How many rows it may make, each counted as often as there are ways for it to come about.
pub fn May::births(self : May) -> Int32 {
  self.came.fold(init=0, (n, one) => n + one.ways.length())
}

///|
/// Of twenty that may each find what the others have made and make one more out of it, there are more ways for a
/// row to come about than can be gone through. So where one effect has more than `most`, all that it makes out of
/// new rows are taken for one, of which only that is known which is so of each. Whether there are such that were
/// not yet among `crowds`.
///
/// It is the ways that are counted and not the rows: how many of these there are is another each time, and must
/// not tell whether an order has to be said. There are at most as many ways as pieces where each finds what one
/// other has made.
pub fn May::crowded(self : May, crowds : Crowds, most : Int32) -> Bool {
  let all : Map[String, Int32] = Map([])
  for one in self.came {
    if one.is_made_of_new() && !crowds.contains(one.by) {
      all[one.by] = all.get(one.by).unwrap_or(0) + one.ways.length()
    }
  }
  let mut any = false
  for by, so_many in all {
    guard so_many > most else { continue }
    // Two of its rows may come about in the same way, and it counts once.
    let ways : Map[Array[Int32], Unit] = Map([])
    for one in self.came {
      if one.by == by && one.is_made_of_new() {
        one.ways.each(way => ways[way] = ())
      }
    }
    guard ways.length() > most else { continue }
    let mut common : Map[String, Holding]? = None
    for one in self.came {
      guard one.by == by && one.is_made_of_new() else { continue }
      match common {
        None => common = Some(one.cells.copy())
        Some(cells) => in_common(cells, one.cells)
      }
    }
    crowds[by] = common.unwrap_or(Map([]))
    any = true
  }
  any
}

///|
/// Whether it is made out of a row that is new itself. It is so in all of its ways, or in none: see `May::comes`.
fn Coming::is_made_of_new(self : Coming) -> Bool {
  self.ways is [[_, _, ..], ..]
}

///|
/// Leaves of the first only what the second has as well.
fn in_common(
  cells : Map[String, Holding],
  other : Map[String, Holding],
) -> Unit {
  for column, value in cells.copy() {
    if other.get(column) != Some(value) {
      cells.remove(column)
    }
  }
}

///|
fn May::gives_(self : May, at : Place, value : Holding?) -> Unit {
  let all = self.gives.get_or_init(at, () => [])
  if !all.contains(value) {
    all.push(value)
  }
}

///|
pub fn May::asked(self : May, ground : &Ground, at : Place) -> Bool {
  if at.any() || !ground.told_apart() {
    return self.asks.iter().any(x => may_be_one(ground, x.0, at))
  }
  self.asks.contains(at) ||
  self.any_asks.iter().any(x => may_be_one(ground, x, at))
}

///|
/// All it may do to this place.
pub fn May::done(self : May, ground : &Ground, at : Place) -> Array[Does] {
  if !at.any() && self.any_does is [] && ground.told_apart() {
    return self.does.get(at).unwrap_or([])
  }
  let out = []
  for one in self.done_near(ground, at, _ => true) {
    out.append(one.1)
  }
  out
}

///|
/// The places it does something to that may be this one, with what it does there. Where the names that are told are
/// always of two, each goes by the name of `at`; else by its own. `matters`: what is done there is looked at at all.
fn May::done_near(
  self : May,
  ground : &Ground,
  at : Place,
  matters : (Array[Does]) -> Bool,
) -> Array[(Place, Array[Does])] {
  let out = []
  if at.any() || !ground.told_apart() {
    for x, all in self.does {
      // Only where something would come of it is it asked whether the two are one place.
      if at.is_like(x) && matters(all) && may_be_one(ground, x, at) {
        out.push((if at.any() { x } else { at }, all))
      }
    }
    return out
  }
  if self.does.get(at) is Some(all) && matters(all) {
    out.push((at, all))
  }
  for x in self.any_does {
    let all = self.does[x]
    if matters(all) && may_be_one(ground, x, at) {
      out.push((at, all))
    }
  }
  out
}

///|
/// One piece, looked at before it is done.
pub(all) struct Guess {
  /// The rows as the layer has found them.
  ground : &Ground
  /// What the others of its layer may have done by its turn.
  others : &Others
  piece : Int32
  rule : Rule
  stand : Stand
  /// Only which row, key or set the rule is about is asked, and not what it does.
  only_about : Bool
  /// The row that has its turn, where the same rule may have done something before: the rows of a set that
  /// have their turns one after the other, and the making of this very row. That it finds done.
  turn : @plan.RowKey?
  /// What this piece may do, as far as that has been told.
  own : May
  /// The rows that others may make, and the keys that rows may have come to have or left by its turn.
  near : Near
  /// What its own births have in common, where there are too many ways for them to come about.
  crowds : Crowds
  /// The ways in which the rows of the layer may come to be, one after the other.
  ways : Map[@plan.RowKey, Array[Array[Int32]]]
  /// Something was missing that has to be read first.
  lacks : Ref[Bool]
}

///|
/// The rows an expression speaks of.
pub(all) struct Spoken {
  host : Known?
  /// The host once the arm has changed it.
  after : Known?
  line : Known?
  /// Of whom it is asked whether he still counts.
  me : Known?
}

///|
fn Spoken::of(host : Known?) -> Spoken {
  { host, after: None, line: host, me: None, }
}

///|
/// The host as it is looked at: which row, and what is known of it.
pub(all) struct Known {
  row : @plan.RowKey
  cells : Map[String, Holding]
  /// What these are wherever anything is done with the row: see `Guess::where_it_holds`.
  so : @plan.Cells
  /// Of a new one, whose turns it may have come about by, in each of the ways: see `Coming`. One that is there has
  /// come about by nobody's, and there are none. They are told only when somebody asks: there may be as many as the
  /// layer has turns.
  ways : Array[() -> Array[Array[Int32]]]
}

///|
/// Whether it has come about in this layer.
fn Known::is_new(self : Known) -> Bool {
  self.ways is [_, ..]
}

///|
/// Which one it is is known at most, and nothing else.
fn Known::bare(row : @plan.RowKey) -> Known {
  { row, cells: Map([]), so: Map([]), ways: [], }
}

///|
/// All the ways in which it may have come about, each once.
fn Known::all_ways(self : Known) -> Array[Array[Int32]] {
  if self.ways is [one] {
    return one()
  }
  let all : Map[Array[Int32], Unit] = Map([])
  for some in self.ways {
    for way in some() {
      all[way] = ()
    }
  }
  all.keys().collect()
}

///|
fn Guess::facts(self : Guess) -> Facts {
  self.ground.facts()
}

///|
/// The row as the layer has found it. Where it has not been read yet, it is, and all is looked at once
/// more: what is told must not hang on what happens to have been read.
fn Guess::row(self : Guess, key : @plan.RowKey) -> @plan.Cells? {
  guard !is_any(key.id) && !self.ways.contains(key) else { return None }
  self.ground.row(key) catch {
    _ => {
      self.lacks.val = true
      None
    }
  }
}

///|
/// The same for one of which something is known. One that is only to come is not looked for: there may be hundreds
/// of these, and the database knows none.
fn Guess::found(self : Guess, one : Known) -> @plan.Cells? {
  guard !one.is_new() else { return None }
  self.row(one.row)
}

///|
/// Whether this may have been written by the time its turn comes: by those before it, or by the same rule
/// for another row of the set, where they have their turns one after the other.
fn Guess::moves(self : Guess, row : @plan.RowKey, column : String) -> Bool {
  self.others.loose(row.entity, column) != Kept ||
  self.moved_by_its_own(row, column, _ => true)
}

///|
/// Whether another row of the same set, or the making of this very row, may have written this by the time its turn
/// comes, in a way that `counts`.
///
/// Where only one or two rows of a set are looked at, any other does the same: so what one does to a row that is
/// not its own, any may have done to this one; and what one does to its own, another has done to another row.
fn Guess::moved_by_its_own(
  self : Guess,
  row : @plan.RowKey,
  column : String,
  counts : (Act) -> Bool,
) -> Bool {
  guard self.turn is Some(turn) else { return false }
  let writes = (d : Does) => !(d.act is Makes(_)) && counts(d.act)
  if self.ground.every_row() {
    return self.own
      .done(self.ground, Cell(row, column))
      .iter()
      .any(d => writes(d) && (d.row != Some(turn) || is_crowd(turn.id)))
  }
  for at, all in self.own.does {
    if at is Cell(r, c) &&
      r.entity == row.entity &&
      c == column &&
      all.iter().any(d => writes(d) && (row != turn || d.row != Some(r))) {
      return true
    }
  }
  false
}

///|
/// A row in every state in which it may be found when the turn comes: the one it has been in, and those into which
/// the ones before may have brought it. Where these cannot be told it is as it is known. `was`: what stood in it.
fn Guess::as_found(
  self : Guess,
  host : Known,
  was : Map[String, Holding],
) -> Array[Known] {
  // One that stands for many is in no one state.
  guard !is_crowd(host.row.id) &&
    self.facts().entity(host.row.entity) is Some(entity) else {
    return [host]
  }
  let mut all = [host.cells]
  for column in entity.columns {
    let name = column.name
    guard column.how is State(_) &&
      !host.cells.contains(name) &&
      was.get(name) is Some(before) &&
      self.others.loose(entity.name, name) is To(moved) &&
      // A row that is taken away is in no state at all.
      !self.moved_by_its_own(host.row, name, act => !(act is Goes)) else {
      continue
    }
    let states = [before]
    for state in moved {
      let state = written(Text(state))
      if !states.contains(state) {
        states.push(state)
      }
    }
    guard all.length() * states.length() <= most_ways else { continue }
    let more = []
    for cells in all {
      for state in states {
        let cells = cells.copy()
        cells[name] = state
        more.push(cells)
      }
    }
    all = more
  }
  all.map(cells => { ..host, cells, })
}

///|
/// The same of one that is there, and has been in the state that stands in these.
fn Guess::found_as(
  self : Guess,
  row : @plan.RowKey,
  cells : @plan.Cells,
) -> Array[Known] {
  let was = Map([])
  for column, value in cells {
    was[column] = written(value)
  }
  self.as_found(self.known(row, cells), was)
}

///|
/// The same of a row that somebody makes who comes before.
fn Guess::found_new(
  self : Guess,
  one : Coming,
  ways? : () -> Array[Array[Int32]],
) -> Array[Known] {
  let known = self.known_new(one)
  let known = match ways {
    Some(ways) if known.is_new() => { ..known, ways: [ways], }
    _ => known
  }
  self.as_found(known, one.cells)
}

///|
fn Guess::row_known(self : Guess, row : @plan.RowKey) -> Known {
  match self.row(row) {
    Some(found) => self.known(row, found)
    None => Known::bare(row)
  }
}

///|
/// What of this row cannot be another when its turn comes.
fn Guess::known(self : Guess, row : @plan.RowKey, cells : @plan.Cells) -> Known {
  let out : Map[String, Holding] = Map([])
  if self.facts().entity(row.entity) is Some(entity) {
    for column in entity.columns {
      guard cells.get(column.name) is Some(value) else { continue }
      let stays = self.facts().steady(row.entity, column.name) ||
        (
          (
            column.how is State(_) ||
            column.ty.points_to() is Some(_) ||
            self.facts().groups.contains((row.entity, column.name))
          ) &&
          !self.moves(row, column.name)
        )
      if stays {
        out[column.name] = {
          value,
          lasts: self.facts().may_rule_out(row.entity, column.name),
        }
      }
    }
  }
  { ..Known::bare(row), cells: out, }
}

///|
/// What of these stays as it is whatever the others do, `own` being the column it writes itself.
fn Guess::settled_of(
  self : Guess,
  entity : String,
  cells : Map[String, Holding],
  own : String,
) -> Map[String, Holding] {
  let out : Map[String, Holding] = Map([])
  for column, value in cells {
    if column == own || !self.others.shifting(entity, column) {
      out[column] = value
    }
  }
  out
}

///|
/// A new row stands as it was born until somebody writes it.
fn Guess::known_new(self : Guess, one : Coming) -> Known {
  let out : Map[String, Holding] = Map([])
  for column, value in one.cells {
    if self.facts().steady(one.row.entity, column) ||
      !self.moves(one.row, column) {
      out[column] = value
    }
  }
  // The cells of a row that is not there yet have no names of their own.
  {
    row: one.row,
    cells: out,
    so: names_of(out),
    // What has been handed over was there before the first of them.
    ways: if one.ways is [[], ..] {
      []
    } else {
      [() => one.ways]
    },
  }
}

///|
/// In which ways this very row may come about. None where nobody makes it.
fn Guess::ways_of(self : Guess, row : @plan.RowKey) -> Array[Array[Int32]]? {
  if self.ground.told_apart() {
    return self.ways.get(row)
  }
  let out = []
  for one, ways in self.ways {
    if one_row(self.ground, one, row) {
      out.append(ways)
    }
  }
  if out is [] {
    None
  } else {
    Some(out)
  }
}

///|
/// A new row that somebody has given the key that is looked for, and that was born with another, in every way it may
/// have come about. Each piece has its turn once: so it finds only what has come about without it.
fn Guess::known_as(self : Guess, row : @plan.RowKey) -> Array[Known] {
  let out = []
  for
    one in self.near.found(
      Of_row(row),
      new => one_row(self.ground, new.row, row),
      without=self.piece,
    ) {
    out.append(self.found_new(one.0, ways=one.1))
  }
  guard out is [] else { return out }
  // Which one it is is known, and nothing else.
  match self.ways_of(row) {
    None => out.push(Known::bare(row))
    Some(ways) => {
      let ways = ways.filter(way => !way.contains(self.piece))
      if ways is [_, ..] {
        out.push({ ..Known::bare(row), ways: [() => ways], })
      }
    }
  }
  out
}

///|
/// The host as an expression speaks of it. A row that is there is read, but for what it has to be wherever this is
/// done; of one that is only made in the layer there is no more than is known.
fn Guess::at(self : Guess, host : Known) -> At {
  let cells = match self.found(host) {
    Some(_) if host.so.is_empty() => return Row(host.row)
    Some(found) => found.copy()
    None => names_of(host.cells)
  }
  for column, value in host.so {
    cells[column] = value
  }
  Given(host.row.entity, host.row.id, cells)
}

///|
/// A row that somebody makes of whom nothing is said: it may be as it is born, as the one that makes it leaves it, or
/// as another has left it that finds it, and of whom it is not said that he comes after this one. Each column by itself
/// is one or the other; where it cannot be told what is written, the column is not known.
///
/// What stands in it then may be gone by only where it does not hang on the numbers there happen to be. A state may
/// be, and what never changes; of another column nobody can tell whether it is written before this one looks.
fn Guess::left_new(self : Guess, one : Coming) -> Array[Known] {
  let born = self.known_new(one)
  let as_left = self.others.as_left()
  let out = []
  let starts = if as_left {
    one.left.map(cells => self.known_new({ ..one, cells, }).cells)
  } else {
    [born.cells]
  }
  for start in starts {
    let mut all = [start]
    for column in start.keys().collect() {
      let values : Array[Holding?] = []
      let add = (value : Holding?) => {
        let value = if value is Some({ lasts: true, .. }) {
          value
        } else {
          None
        }
        if !values.contains(value) {
          values.push(value)
        }
      }
      if !as_left {
        for cells in one.left {
          let value = cells.get(column)
          if value != one.cells.get(column) {
            self.ground.saw(AsBorn("\{one.row.entity}.\{column}"), None, None)
            add(value)
          }
        }
      }
      self.others.later(self, one, column).each(add)
      guard values is [_, ..] else { continue }
      let more = []
      let told = values.iter().all(v => v is Some(_)) &&
        all.length() * (values.length() + 1) <= most_ways
      for cells in all {
        if told {
          more.push(cells)
        }
        for value in values {
          let cells = cells.copy()
          match value {
            Some(value) if told => cells[column] = value
            _ => cells.remove(column)
          }
          if !more.contains(cells) {
            more.push(cells)
          }
        }
      }
      all = more
    }
    for cells in all {
      if !out.contains(cells) {
        out.push(cells)
      }
    }
  }
  out.map(cells => { ..born, cells, })
}

///|
/// What a rule may write into this column of a new row that it finds, told from its declaration and of a rule that does
/// not have its turn: so only what is the same for whoever says it of this row, and whenever. None: something of which
/// it is not known what it is, or which would be another with other numbers.
pub fn Guess::written_by(
  self : Guess,
  step : @plan.StepPlan,
  one : Coming,
  column : String,
) -> Array[Holding?] {
  let entity = one.row.entity
  // Its own rows are the only ones into which a rule writes a value. Whatever else it is, is not known.
  guard step.entity == entity else { return [None] }
  let out : Array[Holding?] = []
  let of = Spoken::of(Some(self.known_new(one)))
  for branch in step.branches() {
    guard branch.1 is Apply(effects) else { continue }
    for effect in effects {
      match effect {
        Set(cell) if cell.column == column =>
          out.push(
            if adds_to(column, cell.value) is None &&
              self
              .facts()
              .always(cell.value, payload=self.rule.payload, of=entity) {
              self.given(entity, cell, of) catch {
                _ => None
              }
            } else {
              None
            },
          )
        Moves(column=to_, to~, ..) if to_ == column =>
          out.push(Some(written(Text(to))))
        _ =>
          if self.facts().written_by(entity, [effect]).contains(column) {
            out.push(None)
          }
      }
    }
  }
  out
}

///|
/// Where there are more ways than these that a new row may be, a column that is changed is not known.
let most_ways : Int32 = 32

///|
/// So the name begins of a row that stands for all that one effect makes out of new ones.
const FOR_ALL : String = "some "

///|
/// Whether the id stands for all that one effect makes out of new rows: see `May::crowded`.
pub fn is_crowd(id : String) -> Bool {
  id.has_prefix(FOR_ALL)
}

///|
/// Whether it holds, where that can be told. `row`: the one these cells are of, where it is told which.
fn Guess::holds(
  self : Guess,
  cond : @plan.Ast,
  entity : String,
  cells : Map[String, Holding],
  row? : @plan.RowKey,
) -> Bool? {
  // By whether the very row still counts it is told as by what that asks.
  let cond = cond.in_full()
  let of = (x : @plan.Ast) => {
    let (at, told) = match x {
      Cell(Host | Line, { hops: [], column, .. }) =>
        ((entity, column), cells.get(column))
      Cell(Event, { hops: [], column, .. }) =>
        match self.cause() {
          Some(at) => ((at.row.entity, column), at.cells.get(column))
          None => return None
        }
      _ => return None
    }
    guard told.bind(t => t.rules_out()) is Some(value) &&
      self.facts().is_gone_by(at.0, at.1, value) else {
      return None
    }
    Some((at, value))
  }
  let is_new = (row : @plan.RowKey?) => {
    row.bind(r => self.is_new(r)).map(yes => @plan.Lit::Bool(yes))
  }
  let held = cond.settled(x => {
    match x {
      Cell(Host | Line | Event, { hops: [], .. }) if of(x) is Some((at, value)) &&
        self.ground.told(value) => self.facts().lit_of(at.0, at.1, value)
      Newborn(Host | Line) => is_new(row)
      Newborn(Event) => is_new(self.cause().map(at => at.row))
      _ =>
        self.ground
        .decides(x, x => of(x).map(one => one.1))
        .map(yes => @plan.Lit::Bool(yes))
    }
  })
  match held {
    Some(Bool(b)) => Some(b)
    _ => None
  }
}

///|
/// Whether this dispatch has made the row, as the rule asks for it. One that is there when the layer begins, and of a
/// kind of which nobody before it makes any, has been there before.
fn Guess::is_new(self : Guess, row : @plan.RowKey) -> Bool? {
  guard !is_any(row.id) else { return None }
  let told = self.ground.newborn(row) catch {
    _ => {
      self.lacks.val = true
      None
    }
  }
  match told {
    None if self.others.none_made(row.entity) => Some(false)
    told => told
  }
}

///|
/// The host as it is wherever this holds. What is done with it is done nowhere else, so there a column that
/// has to be 3 is 3: a rule for the third that makes the next one makes the fourth. It need not be asked
/// first whether this is the third.
///
/// Only of a column that cannot be another by the time its turn comes.
fn Guess::where_it_holds(
  self : Guess,
  cond : @plan.Ast,
  host : Known,
  within? : (String, String),
) -> Known raise @eval.Short {
  let cells = host.cells.copy()
  let so = host.so.copy()
  let lasts = (column : String) => {
    self.facts().may_rule_out(host.row.entity, column)
  }
  // Whichever row of the set it is, it is one of the set.
  if within is Some((column, of)) && !cells.contains(column) {
    cells[column] = { value: Text(of), lasts: lasts(column), }
    so[column] = Text(of)
  }
  let left = [cond]
  let nobody = Spoken::of(None)
  while left.pop() is Some(one) {
    match one {
      Apply(And, parts) => left.append(parts)
      Apply(Equal, [Cell(Host | Line, { hops: [], column, .. }), value])
      | Apply(Equal, [value, Cell(Host | Line, { hops: [], column, .. })])
      | Apply(In, [Cell(Host | Line, { hops: [], column, .. }), value]) => {
        guard !(value is IsLive(_, _)) &&
          is_plain(value, _ => false) &&
          !of_the_row(value) else {
          continue
        }
        // Nothing is known of it so far, or it may be another by then: that has to be told apart.
        let open = match cells.get(column).map(t => t.value) {
          Some(Text(s)) if is_any(s) => true
          Some(was) => if self.ground.told(was) { continue } else { false }
          None => true
        }
        guard (
            !open ||
            self.facts().steady(host.row.entity, column) ||
            !self.moves(host.row, column)
          ) &&
          self.sure([value], nobody) else {
          continue
        }
        match self.ground.value(value, self.stand) {
          Null | Gone => ()
          Text(s) if is_any(s) => ()
          v => {
            cells[column] = { value: v, lasts: lasts(column), }
            so[column] = v
          }
        }
      }
      _ => ()
    }
  }
  { ..host, cells, so, }
}

///|
/// **What may be gone by to say that two do not meet**, and nothing else may: what is certain to be so when
/// the turn comes, whatever the numbers happen to be. That is a column that never changes, a value that is
/// written out in the declaration (also where a column is born with it, or is given it later), and a state on
/// which nobody before it moves the row. What another column holds is not: not even where nobody writes it in
/// this dispatch, for with other rows the same rules would be told otherwise. And what has been worked out of
/// such a value goes on being one, in whichever row it is written.
///
/// `Facts::may_rule_out` says it of a column, and this of an expression.
fn Guess::lasts(self : Guess, ast : @plan.Ast, of : Spoken) -> Bool {
  match ast {
    Lit(_) | IdOf(_) => true
    Cell(row, path) =>
      if row is Event && path.hops is [] {
        self.cause().bind(at => at.cells.get(path.column)) is Some(told) &&
        told.lasts
      } else {
        self.walk(May::new(), row, path.hops, of) is Some(at) &&
        self.cell_lasts(at, path.column)
      }
    Apply(_, _) => ast.parts().iter().all(x => self.lasts(x, of))
    Held(h) => {
      let at = self.walk(May::new(), h.on, h.at, of)
      self.lasts(h.body, { ..Spoken::of(at), me: of.me, })
    }
    Mine(_)
    | MineId
    | Claim(_, _)
    | IsLive(_, _)
    | Now
    | Arg(_, _)
    | IfGiven(_, _)
    | Beside(_)
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _)
    | Newborn(_)
    | HowMany(_) => false
  }
}

///|
/// The same of a column of a row of which this is known.
fn Guess::cell_lasts(self : Guess, at : Known, column : String) -> Bool {
  if self.facts().derived.get((at.row.entity, column))
    is Some({ formula: Lookup(path), .. }) {
    return self.walk(May::new(), Host, path.hops, Spoken::of(Some(at)))
      is Some(to) &&
      self.cell_lasts(to, path.column)
  }
  at.cells.get(column) is Some(told) && told.lasts
}

///|
/// The row that has caused the rule. What it was then it stays, but of its columns only those that never change say
/// more than which row it is.
fn Guess::cause(self : Guess) -> Known? {
  match self.stand.event {
    Caused(key, cells) => Some(self.facts().as_was(key, cells))
    _ => None
  }
}

///|
/// A row as it was at some time.
fn Facts::as_was(
  self : Facts,
  row : @plan.RowKey,
  cells : @plan.Cells,
) -> Known {
  let out : Map[String, Holding] = Map([])
  for column, value in cells {
    out[column] = { value, lasts: self.steady(row.entity, column), }
  }
  { ..Known::bare(row), cells: out, }
}

///|
/// A value that is written out.
fn written(value : @plan.Value) -> Holding {
  { value, lasts: true, }
}

///|
/// A row that the decision has handed over. No rule has begun, and so nobody has written it.
fn Facts::as_handed(
  self : Facts,
  row : @plan.RowKey,
  cells : @plan.Cells,
) -> Map[String, Holding] {
  let out : Map[String, Holding] = Map([])
  for column, value in cells {
    out[column] = { value, lasts: self.may_rule_out(row.entity, column), }
  }
  out
}

///|
/// Everything this asks for. Every kind is written here: a new one has to be thought of.
fn Guess::reads(self : Guess, out : May, ast : @plan.Ast, of : Spoken) -> Unit {
  match ast {
    Cell(row, path) => self.way(out, row, path.hops, path.column, of)
    Held(h) => {
      let to = self.walk(out, h.on, h.at, of)
      self.reads(out, h.body, { ..Spoken::of(to), me: of.me, })
    }
    Mine(path) =>
      self.way(out, Host, path.hops, path.column, {
        ..of,
        host: self.mine(path.from, of),
      })
    IsLive(who, id) => {
      self.reads(out, id, of)
      let id = match id {
        Cell(row, path) =>
          match
            self
            .walk(May::new(), row, path.hops, of)
            .bind(k => k.cells.get(path.column))
            .map(t => t.names()) {
            Some(Text(id)) => id
            _ => ANY
          }
        MineId =>
          match (of.me, self.ground.callers()) {
            (Some(me), _) => me.row.id
            (None, [first, ..]) => first.2
            (None, []) => ANY
          }
        IdOf(Host) => of.host.map_or(ANY, k => k.row.id)
        IdOf(Line) => of.line.map_or(ANY, k => k.row.id)
        _ => ANY
      }
      let full = ast.in_full()
      if full != ast && who.of is Some(entity) {
        out.ask(There(self.ground.key(entity.name, id)))
        self.reads(out, full, of)
      } else {
        self.counts(out, who, id)
      }
    }
    HowMany(set) => {
      self.reads(out, set.of, of)
      let any : @plan.RowKey = { entity: set.entity, id: ANY, }
      out.ask(There(any))
      let line = Known::bare(any)
      self.asks_cell(out, line, set.within)
      self.reads(out, set.where_, { ..of, line: Some(line), })
    }
    Apply(_, parts) =>
      for part in parts {
        self.reads(out, part, of)
      }
    // Nothing that a rule can change: which row it is, whether this dispatch has made it, and what is one for
    // the whole dispatch.
    IdOf(Host | Line | After | Event | Was)
    | Newborn(Host | Line | After | Event | Was)
    | MineId
    | Claim(_, _)
    | Lit(_)
    | Now
    | EvenLate(_)
    | Received
    | Setting(_, _)
    | Answer(_, _) => ()
    // A rule has none of these. Should one ever have, it is not known what it goes by.
    IdOf(Beside(_)) | Newborn(Beside(_)) | Arg(_, _) => self.strange(ast)
    IfGiven(_, _) | Beside(_) => {
      self.strange(ast)
      for part in ast.parts() {
        self.reads(out, part, of)
      }
    }
  }
}

///|
fn Guess::strange(self : Guess, ast : @plan.Ast) -> Unit {
  self.ground.strange(@debug.to_string(ast))
}

///|
/// The row of whoever is asked about, or of whoever calls.
fn Guess::mine(self : Guess, entity : String, of : Spoken) -> Known? {
  if of.me is Some(me) && me.row.entity == entity {
    return Some(me)
  }
  guard self.ground.callers().iter().find_first(l => l.0 == entity)
    is Some(layer) else {
    return None
  }
  Some(self.row_known(self.ground.key(entity, layer.2)))
}

///|
/// What is asked to tell whether he still counts, and all those he acts through.
fn Guess::counts(
  self : Guess,
  out : May,
  who : @plan.WhoPlan,
  id : String,
) -> Unit {
  let mut id = id
  for layer in who.counted_by_layer() {
    let (who, terms) = layer
    guard who.of is Some(entity) else { return }
    let row = self.ground.key(entity.name, id)
    out.ask(There(row))
    let one = self.row_known(row)
    let of : Spoken = { host: None, after: None, line: None, me: Some(one), }
    for term in terms {
      self.reads(out, term.cond, of)
    }
    if who.layer is Some(below) {
      let { hops, column, .. } = below.through
      let from = Spoken::of(Some(one))
      self.way(out, Host, hops, column, from)
      id = match
        self
        .walk(May::new(), Host, hops, from)
        .bind(k => k.cells.get(column))
        .map(t => t.names()) {
        Some(Text(id)) => id
        _ => ANY
      }
    }
  }
}

///|
/// The row an expression speaks of, after these references.
fn Guess::walk(
  self : Guess,
  out : May,
  row : @plan.Row,
  hops : Array[@plan.Hop],
  of : Spoken,
) -> Known? {
  let start = match row {
    Host => of.host
    Line => of.line
    After => of.after
    Event =>
      match self.stand.event {
        Caused(key, cells) | Kept(key, cells) => Some(self.known(key, cells))
        Row(key) => Some(self.row_known(key))
        Given(entity, id, cells) =>
          Some(self.facts().as_was({ entity, id, }, cells))
      }
    Was =>
      match self.stand.was {
        Some(Caused(key, cells) | Kept(key, cells)) =>
          Some(self.facts().as_was(key, cells))
        Some(Given(entity, id, cells)) =>
          Some(self.facts().as_was({ entity, id, }, cells))
        _ => None
      }
    Beside(_) => None
  }
  guard start is Some(at) else { return None }
  let mut at = at
  for hop in hops {
    self.asks_cell(out, at, hop.via)
    let id = match at.cells.get(hop.via).map(t => t.names()) {
      Some(Text(id)) => id
      _ => ANY
    }
    at = self.row_known(self.ground.key(hop.to, id))
    // Also where only what never changes is read of it, for it may be removed.
    out.ask(There(at.row))
  }
  Some(at)
}

///|
fn Guess::way(
  self : Guess,
  out : May,
  row : @plan.Row,
  hops : Array[@plan.Hop],
  column : String,
  of : Spoken,
) -> Unit {
  // What it was then stays what it was.
  if hops is [] && row is Was {
    return
  }
  if hops is [] &&
    row is Event &&
    self.stand.event is (Given(_, _, _) | Kept(_, _)) {
    return
  }
  guard self.walk(out, row, hops, of) is Some(at) else {
    self.ground.strange("\{column} of a row there is none of here")
    return
  }
  self.asks_cell(out, at, column)
}

///|
fn Guess::asks_cell(
  self : Guess,
  out : May,
  at : Known,
  column : String,
) -> Unit {
  if self.facts().derived.get((at.row.entity, column))
    is Some({ formula: Lookup(path), .. }) {
    self.way(out, Host, path.hops, path.column, Spoken::of(Some(at)))
  } else if !self.facts().steady(at.row.entity, column) {
    out.ask(Cell(at.row, column))
  }
}

///|
/// Whether what it comes to is the same whenever its turn comes.
fn Guess::sure(self : Guess, asts : Array[@plan.Ast], of : Spoken) -> Bool {
  let out = May::new()
  for ast in asts {
    self.reads(out, ast, of)
  }
  out.asks
  .iter()
  .all(x => {
    match x.0 {
      Cell(row, column) => !is_any(row.id) && !self.moves(row, column)
      // Where it has been removed by then, there is nothing it comes to.
      There(row) => !is_any(row.id)
      _ => false
    }
  })
}

///|
/// Whether everybody this asks about is there as the layer has found him, and nobody before may take a row away.
/// Of one who is gone it is told that he does not count, and so it is of one who is not there yet: other than
/// where a column of his is read, that is an answer, and it may be another one when the turn comes.
fn Guess::stays_as_told(self : Guess, ast : @plan.Ast, of : Spoken) -> Bool {
  guard !self.others.goes() else { return false }
  let out = May::new()
  self.reads(out, ast, of)
  out.asks
  .keys()
  .all(at => {
    match at {
      There(row) =>
        self.row(row) is Some(_) &&
        !self.own
        .done(self.ground, at)
        .iter()
        .any(d => {
          self.turn is Some(turn) && (d.row != Some(turn) || is_crowd(turn.id))
        })
      _ => true
    }
  })
}

///|
/// A total that goes by this column of the row. `from` and `to`: what is known of the row before and
/// after.
fn Guess::pushes(
  self : Guess,
  out : May,
  row : @plan.RowKey,
  column : String,
  from : Array[Map[String, Holding]],
  to : Map[String, Holding],
  by : Does,
  ways : () -> Array[Array[Int32]],
) -> Unit {
  for d in self.facts().sources.get(row.entity).unwrap_or([]) {
    let moves = d.by.columns().contains(column)
    let valued = match d.formula {
      Count | Lookup(_) => false
      Sum(value) => asks_line(value, column)
      Latest(value~, by~) | Earliest(value~, by~) =>
        asks_line(value, column) || asks_line(by, column)
    }
    guard valued || asks_line(d.where_, column) || moves else { continue }
    let counted = (cells : Map[String, Holding]) => {
      self.holds(d.where_, row.entity, cells)
    }
    // It counts before and after, or neither.
    if !moves {
      let now = counted(to)
      if from.iter().all(c => counted(c) == Some(false)) && now == Some(false) {
        continue
      }
      if !valued {
        let mine = d.where_.in_full().all_of().filter(p => asks_line(p, column))
        let same = mine
          .iter()
          .all(p => {
            let now = self.holds(p, row.entity, to)
            now is Some(_) &&
            from.iter().all(c => self.holds(p, row.entity, c) == now)
          })
        if same {
          continue
        }
      }
    }
    self.push(out, d, to, by, ways)
    if moves {
      for cells in from {
        self.push(out, d, cells, by, ways)
      }
    }
  }
}

///|
/// What is computed from a row of which this is known. `ways`: how all that comes of it may have come about.
fn Guess::push(
  self : Guess,
  out : May,
  d : @plan.DerivedPlan,
  cells : Map[String, Holding],
  by : Does,
  ways : () -> Array[Array[Int32]],
) -> Unit {
  let names = (column : String) => cells.get(column).map(t => t.names())
  guard d.by is Alike(pairs) else {
    guard d.by is Refers(column) else { return }
    match names(column) {
      Some(Text(id)) => self.push_to(out, d, id, by, ways)
      Some(Null) => ()
      _ => self.push_to(out, d, ANY, by, ways)
    }
    return
  }
  guard self.facts().program.key_of_group(d) is Some(nth) &&
    self.facts().limits_of(d.entity) is Some(limits) &&
    limits.keys.get(nth) is Some(plan) else {
    return
  }
  let projects = self.facts().projects.get(d.entity) is Some(one) &&
    one.column == d.column
  let key : @plan.Cells = Map([])
  let mut open = false
  for pair in pairs {
    match names(pair.0) {
      Some(Gone) => return
      Some(Text(s)) if is_any(s) => open = true
      None => open = true
      Some(value) =>
        match self.ground.is_none(value) {
          // It is in no group.
          Some(true) => return
          Some(false) => key[pair.1] = value
          None => open = true
        }
    }
  }
  let name = if open {
    ANY
  } else {
    self.ground.key_name(d.entity, nth, plan, key).unwrap_or(ANY)
  }
  let (hosts, there) = if is_any(name) {
    ([ANY], false)
  } else {
    self.ground.with_key(d.entity, nth, plan, key) catch {
      _ => {
        self.lacks.val = true
        return
      }
    }
  }
  let at = Place::Key(d.entity, nth, name)
  if projects {
    let id = match hosts {
      [id, ..] => id
      [] => self.ground.stands_as(d.entity, nth, name)
    }
    self.stands(out, d, cells, id, at, by, ways, there~)
    return
  }
  for id in hosts {
    self.push_to(out, d, id, by, ways)
  }
  guard !is_any(name) else { return }
  // Or one that is made before. One that comes later finds this row by itself.
  let has_it = (one : Coming) => {
    one.keys.iter().any(k => may_be_one(self.ground, k, at))
  }
  let before = self.near
    .found(With_key(at), has_it, without=self.piece)
    .map(x => x.0)
  for one in [..before, ..out.came.filter(has_it)] {
    self.push_to(out, d, one.row.id, by, ways)
  }
}

///|
/// The row that stands for this group may come or go, and all that is computed from it with it. Whoever brings that
/// about, it comes to the same. `cells`: what is known of one of the group. `there`: it is certain that it is there.
fn Guess::stands(
  self : Guess,
  out : May,
  d : @plan.DerivedPlan,
  cells : Map[String, Holding],
  id : String,
  key : Place,
  by : Does,
  ways : () -> Array[Array[Int32]],
  there~ : Bool,
) -> Unit {
  guard d.by is Alike(pairs) else { return }
  let row : @plan.RowKey = { entity: d.entity, id, }
  let known : Map[String, Holding] = Map([])
  for pair in pairs {
    if cells.get(pair.0) is Some(told) {
      known[pair.1] = told
    }
  }
  let one : Does = { ..by, act: Adds, }
  let told = out.does
    .get(There(row))
    .unwrap_or([])
    .iter()
    .any(x => x.act is Adds && x.row == by.row && physical_equal(x.arm, by.arm))
  if !told {
    out.does_(There(row), one)
    out.does_(key, one)
  }
  self.push_to(out, d, id, by, ways)
  if !there {
    // Out of new rows it may come about in too many ways, as those do that are born.
    let effect = "stands \{d.entity}"
    let all = ways()
    let crowd = if all is [[_, _, ..], ..] {
      self.crowds.get(effect)
    } else {
      None
    }
    if crowd is Some(common) {
      in_common(common, known)
      in_common(known, common)
    }
    out.comes({
      piece: self.piece,
      said: false,
      row,
      cells: known,
      left: [known],
      keys: [key],
      ways: if crowd is Some(_) {
        [[self.piece]]
      } else {
        all
      },
      by: effect,
    })
  }
  for above in self.facts().sources.get(d.entity).unwrap_or([]) {
    self.push(out, above, known, by, ways)
  }
}

///|
/// The ways in which that may come about which it does with this row. Whatever it does more than once is of one turn.
fn Guess::goes_on(self : Guess, host : Known?) -> Array[Array[Int32]] {
  match host {
    Some(host) if host.is_new() =>
      host
      .all_ways()
      .map(way => {
        if way is [.., last] && last == self.piece {
          way
        } else {
          [..way, self.piece]
        }
      })
    _ => [[self.piece]]
  }
}

///|
fn Guess::push_to(
  self : Guess,
  out : May,
  d : @plan.DerivedPlan,
  id : String,
  by : Does,
  ways : () -> Array[Array[Int32]],
) -> Unit {
  let up : @plan.RowKey = { entity: d.entity, id, }
  let at = Place::Cell(up, d.column)
  let one : Does = { ..by, act: Adds, }
  if out.does.get(at) is Some(all) &&
    all
    .iter()
    .any(x => x.act is Adds && x.row == by.row && physical_equal(x.arm, by.arm)) {
    return
  }
  out.does_(at, one)
  let known = self.settled_of(up.entity, self.row_known(up).cells, "")
  self.pushes(out, up, d.column, [known], known, by, ways)
}

///|
fn Guess::writes(
  self : Guess,
  out : May,
  host : Known,
  column : String,
  act : Act,
  arm : Array[@plan.EffectPlan],
  from : Array[Map[String, Holding]],
  to : Map[String, Holding],
  set : Map[String, Holding],
) -> Unit {
  let one : Does = { act, row: Some(host.row), arm, }
  let entity = host.row.entity
  let from = from.map(c => self.settled_of(entity, c, column))
  let to = self.settled_of(entity, to, column)
  let value = match act {
    Moves(_, state) => Some(written(Text(state)))
    _ => set.get(column)
  }
  let is_there = self.found(host) is Some(_)
  for i, column in [column, ..self.facts().tails_of(entity, column)] {
    out.does_(Cell(host.row, column), one)
    if !is_there {
      out.gives_(Cell(host.row, column), if i == 0 { value } else { None })
    }
    self.rekeys(out, host, Some((column, from, to)), true, set, {
      ..one,
      act: Rekeys,
    })
    self.pushes(out, host.row, column, from, to, one, () => {
      self.goes_on(Some(host))
    })
  }
}

///|
/// The state the row is in, where it is told and may be gone by.
fn Guess::state_of(
  self : Guess,
  cells : Map[String, Holding],
  column : String,
) -> String? {
  match cells.get(column).bind(t => t.rules_out()) {
    Some(Text(s) as value) if self.ground.told(value) && !is_any(s) => Some(s)
    _ => None
  }
}

///|
/// The keys that this row has no longer, or comes to have: by a change of one column, of which it is known
/// what the row is before and after; or, where there is none, because the row goes. `is_host`: it is the row
/// that the rule has found, and not one that goes along with it. `set`: what the arm writes into the row,
/// as far as that can be told.
fn Guess::rekeys(
  self : Guess,
  out : May,
  host : Known,
  change : (String, Array[Map[String, Holding]], Map[String, Holding])?,
  is_host : Bool,
  set : Map[String, Holding],
  by : Does,
) -> Unit {
  let entity = host.row.entity
  guard self.facts().limits_of(entity) is Some(limits) else { return }
  let was = match self.found(host) {
    Some(found) => found
    None => names_of(host.cells)
  }
  // Whoever else writes one of these columns may do it first.
  let stays = (column : String) => {
    was.contains(column) && !self.others.shifting(entity, column)
  }
  let written = self.facts().written_by(entity, by.arm)
  for i, plan in limits.keys {
    let mut other = false
    if change is Some((column, from, to)) {
      if plan.columns.contains(column) {
        other = true
      } else if plan.while_ is Some((state, all)) && state == column {
        let inside = (cells : Map[String, Holding]) => {
          self.state_of(cells, state).map(s => all.contains(s))
        }
        let now = inside(to)
        if now is Some(_) && from.iter().all(c => inside(c) == now) {
          continue
        }
      } else {
        continue
      }
    }
    // Where one of the columns cannot be told it may be any key; and with nothing in one it has none.
    let named = (cells : @plan.Cells?) => {
      match cells {
        None => Some(Place::Key(entity, i, ANY))
        Some(cells) =>
          self.ground
          .key_name(entity, i, plan, cells)
          .map(name => Place::Key(entity, i, name))
      }
    }
    let before = if is_host &&
      out.key is Some(Key(of, nth, _) as at) &&
      of == entity &&
      nth == i {
      Some(at)
    } else {
      named(if plan.columns.iter().all(stays) { Some(was) } else { None })
    }
    let after = if other {
      let now : @plan.Cells = Map([])
      for column in plan.columns {
        if written.contains(column) {
          if set.get(column) is Some(told) {
            now[column] = told.names()
          }
        } else if stays(column) {
          now[column] = was[column]
        }
      }
      named(
        if now.length() == plan.columns.length() {
          Some(now)
        } else {
          None
        },
      )
    } else {
      None
    }
    // It is given the key it has.
    if before is Some(at) && !at.any() && after == before {
      continue
    }
    for at in [before, after] {
      if at is Some(at) {
        out.does_(at, by)
      }
    }
  }
}

///|
fn Guess::effects(
  self : Guess,
  out : May,
  then : @plan.ThenPlan,
  host : Known?,
  way : String,
  sought? : Place,
) -> Unit raise @eval.Short {
  guard !self.only_about && then is Apply(effects) else { return }
  let before = out.purpose
  out.purpose = Working
  let of : Spoken = {
    ..Spoken::of(host),
    after: host.map(h => self.changed_by(h, effects)),
  }
  // What it writes, where that is the same whenever it is done. What is added to may be more by then.
  let set : Map[String, Holding] = Map([])
  if host is Some(host) {
    for effect in effects {
      if effect is Set(cell) &&
        adds_to(cell.column, cell.value) is None &&
        self.given(host.row.entity, cell, of) is Some(value) {
        set[cell.column] = value
      }
    }
  }
  for n, effect in effects {
    match effect {
      Set(cell) => {
        let act = match adds_to(cell.column, cell.value) {
          Some(x) => {
            self.reads(out, x, of)
            Act::Adds
          }
          None => {
            self.reads(out, cell.value, of)
            if self
              .facts()
              .always(
                cell.value,
                payload=self.rule.payload,
                of=self.rule.step.entity,
              ) {
              Same(cell.value)
            } else {
              Sets
            }
          }
        }
        if host is Some(host) {
          let to = host.cells.copy()
          to.remove(cell.column)
          self.writes(
            out,
            host,
            cell.column,
            act,
            effects,
            [host.cells],
            to,
            set,
          )
        }
      }
      SetIfGiven(cell) => {
        self.reads(out, cell.value, of)
        if host is Some(host) {
          let to = host.cells.copy()
          to.remove(cell.column)
          self.writes(
            out,
            host,
            cell.column,
            Sets,
            effects,
            [host.cells],
            to,
            set,
          )
        }
      }
      Moves(column~, from~, to~, or_refuse=_) =>
        if host is Some(host) {
          let with_ = (state : String) => {
            let cells = host.cells.copy()
            cells[column] = written(Text(state))
            cells
          }
          let was = match self.state_of(host.cells, column) {
            Some(s) => [s]
            None => from
          }
          self.writes(
            out,
            host,
            column,
            Moves(column, to),
            effects,
            was.map(with_),
            with_(to),
            set,
          )
        }
      Rewrite(columns) =>
        if host is Some(host) {
          for column in columns {
            let to = host.cells.copy()
            to.remove(column)
            self.writes(out, host, column, Sets, effects, [host.cells], to, set)
          }
        }
      Born(entity~, cells) => {
        for cell in cells {
          self.reads(out, cell.value, of)
        }
        ignore(
          self.born(out, entity, cells, of, effects, "\{way}.\{n}", sought?),
        )
      }
      Remove =>
        if host is Some(host) {
          self.gone(
            out,
            host,
            { act: Goes, row: Some(host.row), arm: effects, },
            Map([]),
          )
        }
    }
  }
  out.purpose = before
}

///|
/// What is known of the host once these have been done to it. Of what they write only a state is known.
fn Guess::changed_by(
  self : Guess,
  host : Known,
  effects : Array[@plan.EffectPlan],
) -> Known {
  let cells = host.cells.copy()
  for effect in effects {
    match effect {
      Set(cell) | SetIfGiven(cell) => cells.remove(cell.column)
      Moves(column~, to~, ..) => cells[column] = written(Text(to))
      Rewrite(columns) => columns.each(c => cells.remove(c))
      Born(entity=_, _) | Remove => ()
    }
  }
  if self.facts().entity(host.row.entity) is Some(entity) {
    for column in entity.columns {
      if column.how is Tail(of, _) && !cells.contains(of) {
        cells.remove(column.name)
      }
    }
  }
  { ..host, cells, }
}

///|
/// The row goes, and with it those that go when it does. `been`: those that were met on the way.
fn Guess::gone(
  self : Guess,
  out : May,
  host : Known,
  by : Does,
  been : Map[@plan.RowKey, Unit],
) -> Unit {
  guard !been.contains(host.row) else { return }
  let is_host = been.is_empty()
  been[host.row] = ()
  let entity = host.row.entity
  let host = { ..host, cells: self.settled_of(entity, host.cells, ""), }
  out.does_(There(host.row), by)
  self.rekeys(out, host, None, is_host, Map([]), { ..by, act: Rekeys, })
  if self.facts().entity(entity) is Some(plan) {
    for column in plan.columns {
      if !(column.how is Derived) {
        out.does_(Cell(host.row, column.name), by)
      }
    }
  }
  for d in self.facts().sources.get(entity).unwrap_or([]) {
    if self.holds(d.where_, entity, host.cells) != Some(false) {
      self.push(out, d, host.cells, by, () => self.goes_on(Some(host)))
    }
  }
  for one in self.facts().removed_too(entity) {
    let (entity, column) = one
    for row in self.pointing(entity, column, host) {
      // Those that point at one of their own kind may go on without end where not every row is looked at: only two
      // are told apart then.
      let row = if !self.ground.every_row() &&
        been.keys().filter(k => k.entity == entity).count() > 1 {
        self.any_there(entity)
      } else {
        row
      }
      self.gone(out, row, by, been)
    }
    // Were it first, one that another makes would go along.
    for
      one in self.near.made(Leading(entity, column, host.row.id), one => {
        one.row.entity == entity &&
        self.may_lead_to(one.cells.get(column), host.row.id)
      }) {
      if !one.said {
        out.does_(There(one.row), { ..by, act: Counts, })
      }
    }
  }
}

///|
/// Whether this reference may be to the row with this id.
fn Guess::may_lead_to(self : Guess, told : Holding?, id : String) -> Bool {
  guard told is Some(told) else { return true }
  told.names() is Text(to) && self.ground.same(to, id) != Some(false)
}

///|
/// Any row that goes along with one that is removed. What others make beside the rule is looked at for each by what it
/// points at (`Guess::gone`), and so it is not among these.
fn Guess::any_there(self : Guess, entity : String) -> Known {
  let id = if self.near.any(entity, said=true) { ANY } else { ANY_THERE }
  Known::bare({ entity, id, })
}

///|
/// The rows that go along with one that is removed, those included that somebody makes.
fn Guess::pointing(
  self : Guess,
  entity : String,
  column : String,
  of : Known,
) -> Array[Known] {
  let id = of.row.id
  guard !is_any(id) else { return [self.any_there(entity)] }
  let out = []
  // No row of the database points at one that is only to come.
  let there = if of.is_new() {
    []
  } else {
    self.ground.children(entity, column, id) catch {
      _ => {
        self.lacks.val = true
        []
      }
    }
  }
  for id in there {
    out.push(self.row_known(self.ground.key(entity, id)))
  }
  for
    one in self.near.found(Leading(entity, column, id), one => {
      one.row.entity == entity && self.may_lead_to(one.cells.get(column), id)
    }) {
    out.push(self.known_new(one.0))
  }
  out
}

///|
/// What a cell of a new row holds, where it is the same whenever it is made.
fn Guess::given(
  self : Guess,
  entity : String,
  cell : @plan.CellPlan,
  of : Spoken,
) -> Holding? raise @eval.Short {
  let cell = { ..cell, value: cell.value.in_full().either_way(), }
  guard self.sure([cell.value], of) else { return None }
  guard is_plain(cell.value, _ => false) else { return None }
  // Of a row that is not there as the layer has found them, no more can be told than is known of it.
  let unread = of.host is Some(host) && self.found(host) is None
  let mut told = true
  cell.value.walk(x => {
    match x {
      IsLive(_, _) => if !self.stays_as_told(x, of) { told = false }
      // It may be one row or another.
      IdOf(Host) =>
        if of.host is Some(host) && is_any(host.row.id) {
          told = false
        }
      Cell(Host, path) =>
        if unread &&
          of.host is Some(host) &&
          !host.cells.contains(path.first_column()) {
          told = false
        }
      _ => ()
    }
  })
  guard told else { return None }
  let value = self.ground.cell(
    entity,
    cell,
    self.stand,
    of.host.map(h => self.at(h)),
  ) catch {
    NotRead(_, _) as error => raise error
    _ => return None
  }
  if value is Text(s) && is_any(s) {
    return None
  }
  Some({
    value,
    // Such a column is one that may be gone by, whatever it was given.
    lasts: self.facts().may_rule_out(entity, cell.column) ||
    self.lasts(cell.value, of),
  })
}

///|
/// `sought`: the key that a row was looked for by, and none was found. A new row that has this key, or of
/// which it cannot be told that it has not, is the one that would have been taken.
fn Guess::born(
  self : Guess,
  out : May,
  entity : String,
  cells : Array[@plan.CellPlan],
  of : Spoken,
  arm : Array[@plan.EffectPlan],
  way : String,
  sought? : Place,
) -> Coming raise @eval.Short {
  let known : Map[String, Holding] = Map([])
  for cell in cells {
    if self.given(entity, cell, of) is Some(value) {
      known[cell.column] = value
    }
  }
  // Whoever makes it, a column that is not given is born with this.
  if self.facts().entity(entity) is Some(plan) {
    for column in plan.columns {
      guard !cells.iter().any(c => c.column == column.name) else { continue }
      match column.how {
        Kept(Ok(value)) => known[column.name] = written(value)
        Kept(Err(_)) => known[column.name] = written(Null)
        Caller(kind) =>
          if self.ground
            .callers()
            .iter()
            .find_first(l => l.0 == kind || l.1 == kind)
            is Some(layer) {
            known[column.name] = written(
              Text(self.ground.key(layer.0, layer.2).id),
            )
          }
        _ => ()
      }
    }
  }
  // A row that it has made itself and goes on with is of the same turn.
  let ways = self.goes_on(of.host)
  let crowd = if ways is [[_, _, ..], ..] { self.crowds.get(way) } else { None }
  if crowd is Some(common) {
    in_common(common, known)
    in_common(known, common)
  }
  let names = names_of(known)
  let keys = []
  let host = of.host.map_or("", h => ".\{h.row.id}")
  let all = "\{FOR_ALL}\{self.piece}\{way}"
  let mut ids = match (crowd, self.rule.step.host) {
    (None, _) => [self.ground.new_row("\{self.piece}\{host}\{way}")]
    // Of a set each row may have made one: that there are two is told all the same.
    (Some(_), Each(_)) => ["\{all} 1", "\{all} 2"]
    (Some(_), _) => [all]
  }
  if self.facts().limits_of(entity) is Some(limits) {
    for i, plan in limits.keys {
      // Born in a state in which the key does not hold.
      if plan.while_ is Some((state, all)) &&
        self.state_of(known, state) is Some(s) &&
        !all.contains(s) {
        continue
      }
      if plan.columns.iter().all(c => known.contains(c)) {
        if self.ground.key_name(entity, i, plan, names) is Some(name) {
          if keys is [] && !is_any(name) {
            ids = [self.ground.new_with_key(entity, i, name)]
          }
          keys.push(Place::Key(entity, i, name))
        }
      } else {
        keys.push(Place::Key(entity, i, ANY))
      }
    }
  }
  let takes = sought is Some(at) &&
    keys.iter().any(k => may_be_one(self.ground, k, at))
  let by : Does = { act: Makes(takes), row: of.host.map(h => h.row), arm, }
  numbered(self.ground, out, entity, names)
  let rows = ids.map(id => @plan.RowKey::{ entity, id, })
  for row in rows {
    out.does_(There(row), by)
  }
  for key in keys {
    out.does_(key, by)
  }
  if self.facts().entity(entity) is Some(plan) {
    for column in plan.columns {
      if !(column.how is Derived) {
        for row in rows {
          out.does_(Cell(row, column.name), by)
        }
      }
    }
  }
  let all = rows.map(row => Coming::{
    piece: self.piece,
    said: false,
    row,
    cells: known,
    left: [known],
    keys,
    ways: if crowd is Some(_) {
      [[self.piece]]
    } else {
      ways
    },
    by: way,
  })
  for one in all {
    out.comes(one)
  }
  // It may count for itself.
  for d in self.facts().sources.get(entity).unwrap_or([]) {
    if self.holds(d.where_, entity, known) != Some(false) {
      self.push(out, d, known, by, () => ways)
    }
  }
  all[0]
}

///|
/// The numbers a new row is given are counted on from those of its group: whoever is second gets
/// another. `cells`: what is known of it.
fn numbered(
  ground : &Ground,
  out : May,
  entity : String,
  cells : @plan.Cells,
) -> Unit {
  guard ground.facts().limits_of(entity) is Some(limits) else { return }
  for one in limits.sequences {
    let (column, group) = one
    out.does_(Next(entity, column, group_of(ground, group, cells)), {
      act: Sets,
      row: None,
      arm: [],
    })
  }
}

///|
/// The group a row belongs to by which this is known of it.
pub fn group_of(
  ground : &Ground,
  group : Array[String],
  cells : @plan.Cells,
) -> String {
  if group.iter().all(c => cells.contains(c)) {
    ground.group_name(group, cells)
  } else {
    ANY
  }
}

///|
/// All that may become of this host. `left`: is told what it may be then.
fn Guess::arms(
  self : Guess,
  out : May,
  host : Known,
  left~ : Array[Map[String, Holding]] = [],
) -> Unit raise @eval.Short {
  guard !self.only_about else { return }
  let of = Spoken::of(Some(host))
  let before = out.purpose
  let leaves = (cells : Map[String, Holding]) => {
    if !left.contains(cells) {
      left.push(cells)
    }
  }
  for i, arm in self.rule.step.arms {
    out.purpose = Deciding(host.row, i)
    let holds = match arm.if_ {
      Always | Otherwise => Some(true)
      When(cond) => {
        self.reads(out, cond, of)
        self.holds(cond, host.row.entity, host.cells, row=host.row)
      }
      Judged(_, a, b, called=_) => {
        self.reads(out, a, of)
        self.reads(out, b, of)
        None
      }
    }
    if holds == Some(false) {
      continue
    }
    let so = match arm.if_ {
      When(cond) if holds is None => self.where_it_holds(cond, host)
      _ => host
    }
    self.effects(out, arm.then, Some(so), ".\{i}")
    match arm.then {
      Apply(effects) => leaves(self.left_by(so, effects))
      Skip(_) => leaves(so.cells)
      // Nothing is left of anything.
      Refuse(_) => ()
    }
    if holds == Some(true) {
      out.purpose = before
      return
    }
  }
  leaves(host.cells)
  out.purpose = before
}

///|
/// What the row is once all of these have been done to it, as far as that can be told.
fn Guess::left_by(
  self : Guess,
  host : Known,
  effects : Array[@plan.EffectPlan],
) -> Map[String, Holding] raise @eval.Short {
  let after = self.changed_by(host, effects)
  let of : Spoken = { ..Spoken::of(Some(host)), after: Some(after), }
  let out = after.cells.copy()
  for effect in effects {
    // What is added to may be more by then.
    if effect is Set(cell) &&
      adds_to(cell.column, cell.value) is None &&
      self.given(host.row.entity, cell, of) is Some(value) {
      out[cell.column] = value
    }
  }
  out
}

///|
/// Whether the rule does nothing to such a row, and refuses nothing.
fn Guess::passes_by(self : Guess, host : Known) -> Bool {
  for arm in self.rule.step.arms {
    let holds = match arm.if_ {
      Always | Otherwise => Some(true)
      When(cond) => self.holds(cond, host.row.entity, host.cells, row=host.row)
      Judged(_, _, _, called=_) => None
    }
    if holds == Some(false) {
      continue
    }
    guard arm.then is Skip(_) else { return false }
    if holds == Some(true) {
      return true
    }
  }
  true
}

///|
pub fn Guess::look(self : Guess) -> May raise @eval.Short {
  let out = May::new()
  let step = self.rule.step
  let entity = step.entity
  let value = (ast : @plan.Ast) => self.ground.value(ast, self.stand)
  let any : Known = Known::bare({ entity, id: ANY, })
  let nobody = Spoken::of(None)
  // The row in every state in which it may be found; and where only its name is known, nothing else of it.
  let host_of = (row : @plan.RowKey) => {
    match self.ground.row(row) {
      Some(found) => self.found_as(row, found)
      None => [Known::bare(row)]
    }
  }
  let by_id = (ast : @plan.Ast, id : @plan.Value, missing : @plan.ThenPlan?) => {
    if !self.sure([ast], nobody) {
      out.ask(There(any.row))
      self.arms(out, any)
    } else if id is Text(id) {
      let row = self.ground.key(entity, id)
      out.ask_host(row)
      out.host = Some(row)
      out.about = Some(There(row))
      let there = self.ground.there(row)
      if there != Some(false) {
        for host in host_of(row) {
          self.arms(out, host)
        }
        guard self.others.goes() || there is None else { return }
      }
    }
    if missing is Some(then) {
      self.effects(out, then, None, ".missing")
    }
  }
  // The rows that have this key or may come to have it, and whether there may be none.
  let by_key = (key : Int32, cells : Array[@plan.CellPlan]) => {
    for cell in cells {
      self.reads(out, cell.value, nobody)
    }
    out.purpose = Working
    guard self.facts().limits_of(entity) is Some(limits) &&
      limits.keys.get(key) is Some(plan) else {
      raise @eval.Short::Wrong("\{entity} has no key \{key}")
    }
    guard self.sure(cells.map(c => c.value), nobody) else {
      out.ask(Key(entity, key, ANY))
      out.ask(There(any.row))
      return ([any], true)
    }
    let of : @plan.Cells = Map([])
    for cell in cells {
      of[cell.column] = self.ground.cell(entity, cell, self.stand, None)
    }
    guard self.ground.key_name(entity, key, plan, of) is Some(name) else {
      return ([], true)
    }
    // Whichever row is found, it has this key.
    let so : @plan.Cells = Map([])
    let known : Map[String, Holding] = Map([])
    for column in plan.columns {
      if !plan.pair && of.get(column) is Some(value) {
        so[column] = value
        known[column] = {
          value,
          lasts: self.facts().may_rule_out(entity, column),
        }
      }
    }
    let any = { ..any, cells: known, so, }
    let at = Place::Key(entity, key, name)
    out.ask(at)
    out.key = Some(at)
    out.about = Some(at)
    let hosts : Array[Known] = []
    // Where among these a row is, by its name and what is known of it. There may be very many ways for it to have come about, and it is all
    // the same what way it is: a row of which the same is known is one of them.
    let at_ : Map[(@plan.RowKey, Int32), Array[Int32]] = Map([])
    let find = (host : Known) => {
      out.ask_host(host.row)
      let nth = at_.get_or_init(
        (host.row, @plan.mark_of(host.cells, x => x.value)),
        () => [],
      )
      match
        nth
        .iter()
        .find_first(i => {
          let h = hosts[i]
          h.cells == host.cells &&
          h.so == host.so &&
          h.is_new() == host.is_new()
        }) {
        Some(i) => hosts[i].ways.append(host.ways)
        None => {
          nth.push(hosts.length())
          hosts.push({ ..host, ways: host.ways.copy(), })
        }
      }
    }
    let (ids, there) = self.ground.with_key(entity, key, plan, of)
    for id in ids {
      let row = self.ground.key(entity, id)
      match self.ground.row(row) {
        Some(found) => self.found_as(row, found).each(find)
        None => find(any)
      }
    }
    let mut free = !there ||
      self.others.goes() ||
      // One that stands for others is gone when the last of them is, or is another's.
      (
        self.facts().projects.get(entity) is Some(d) &&
        self.others.loose(entity, d.column) != Kept
      )
    // Many may have given the key to one row, or taken it: it is one row all the same.
    let taken : Map[@plan.RowKey, Unit] = Map([])
    for one in self.near.keyed(self.ground, at) {
      free = true
      guard one is This(row) && !taken.contains(row) else { continue }
      taken[row] = ()
      let found = if is_any(row.id) {
        [any]
      } else {
        match self.row(row) {
          Some(found) => self.found_as(row, found)
          None => self.known_as(row)
        }
      }
      found.each(find)
    }
    // What one makes of which nothing says that it is first, is not there to be found.
    for
      one in self.near.found(
        With_key(at),
        one => {
          one.row.entity == entity &&
          one.keys.iter().any(k => may_be_one(self.ground, k, at))
        },
        without=self.piece,
      ) {
      self.found_new(one.0, ways=one.1).each(find)
    }
    (hosts, free)
  }
  // The key that a row is looked for by, as far as it can be told.
  let key_of = (key : Int32) => out.key.unwrap_or(Key(entity, key, ANY))
  // There is one now. It is said all the same that there has to be one when it is done.
  let takes = (key : Int32) => {
    out.does_(key_of(key), { act: Takes, row: None, arm: [], })
  }
  if step.line is Some(line) {
    let by = May::new()
    for one in line.by {
      self.reads(by, one.0, nobody)
    }
    for at, _ in by.asks {
      out.turns[at] = ()
    }
  }
  match step.host {
    At(ById(ast, missing~)) => {
      self.reads(out, ast, nobody)
      by_id(ast, value(ast), missing)
    }
    At(ByMaybe(ast, none=then, missing~)) => {
      self.reads(out, ast, nobody)
      let id = value(ast)
      if self.ground.is_none(id) != Some(false) || !self.sure([ast], nobody) {
        self.effects(out, then, None, ".nobody")
      }
      by_id(ast, id, missing)
    }
    At(OwnRow) => {
      let row = self.ground.key(entity, self.stand.event.id())
      out.ask_host(row)
      out.host = Some(row)
      out.about = Some(There(row))
      if self.ground.row(row) is Some(found) {
        for host in self.found_as(row, found) {
          self.arms(out, host)
        }
      }
    }
    At(ByKey(key~, cells, missing~)) => {
      let (hosts, free) = by_key(key, cells)
      for host in hosts {
        self.arms(out, host)
      }
      if free {
        self.effects(out, missing, None, ".missing", sought=key_of(key))
      } else {
        // What would be made if there were none, is not done: it only tells whether it would have the key.
        let aside = May::new()
        self.effects(aside, missing, None, ".missing", sought=key_of(key))
        if aside.does
          .iter()
          .any(x => {
            x.1
            .iter()
            .any(d => {
              d.act is Makes(true) ||
              (
                d.act is Adds &&
                x.0 is Key(_, _, _) &&
                may_be_one(self.ground, x.0, key_of(key))
              )
            })
          }) {
          takes(key)
        }
      }
    }
    At(OrBorn(key~, cells, rest~)) => {
      let (hosts, free) = by_key(key, cells)
      for cell in rest {
        self.reads(out, cell.value, nobody)
      }
      if free {
        let one = self.born(
          out,
          entity,
          [..cells, ..rest],
          nobody,
          [],
          ".new",
          sought=key_of(key),
        )
        let guess = { ..self, turn: Some(one.row), }
        let left = []
        guess.arms(out, guess.known_new(one), left~)
        if left is [_, ..] {
          one.left.clear()
          one.left.append(left)
        }
      } else {
        takes(key)
      }
      for host in hosts {
        self.arms(out, host)
      }
    }
    Each(each) => self.look_through(out, each)
  }
  out
}

///|
fn Guess::look_through(
  self : Guess,
  out : May,
  each : @plan.EachPlan,
) -> Unit raise @eval.Short {
  let step = self.rule.step
  let entity = step.entity
  let nobody = Spoken::of(None)
  self.reads(out, each.of, nobody)
  // Without an order all rows of the set find the same.
  let turn_of = (row : @plan.RowKey) => {
    if each.order is By(_) {
      { ..self, turn: Some(row), }
    } else {
      self
    }
  }
  // What each row may do, all that may be known of it taken together.
  let rows : Map[@plan.RowKey, May] = Map([])
  let look_at = (guess : Guess, host : Known) => {
    let may = rows.get_or_init(host.row, () => {
      let may = May::new()
      may.host = Some(host.row)
      may.ask_host(host.row)
      may
    })
    let of = Spoken::of(Some(host))
    may.purpose = Deciding(host.row, 0)
    guess.asks_cell(may, host, each.within)
    guess.reads(may, each.where_, of)
    may.purpose = Working
    if each.order is By(by) {
      for column in by {
        guess.asks_cell(may, host, column.0)
      }
    }
    may
  }
  let one = (guess : Guess, host : Known) => {
    let may = look_at(guess, host)
    if guess.holds(each.where_, entity, host.cells, row=host.row) != Some(false) {
      guess.arms(may, guess.where_it_holds(each.where_, host))
    }
  }
  if self.sure([each.of], nobody) {
    guard self.ground.value(each.of, self.stand) is Text(of) else { return }
    let anchor = self.ground.key(each.anchor, of)
    out.purpose = Working
    out.ask(There(anchor))
    out.about = Some(There(anchor))
    guard self.ground.row(anchor) is Some(_) && !self.only_about else { return }
    for id in self.ground.members(each, entity, anchor.id) {
      let row = self.ground.key(entity, id)
      if self.ground.row(row) is Some(found) {
        let guess = turn_of(row)
        for host in guess.found_as(row, found) {
          one(guess, host)
        }
      }
    }
    self.look_at_new(each, anchor.id, turn_of, look_at)
  } else {
    self.look_at_new(each, ANY, turn_of, look_at)
    for id in any_two {
      let row : @plan.RowKey = { entity, id, }
      one(turn_of(row), Known::bare(row))
    }
  }
  for _, may in rows {
    out.each.push(may)
    out.with_(may)
  }
}

///|
/// The rows that others may make, and that may come to be among those of the set. `of`: its anchor.
fn Guess::look_at_new(
  self : Guess,
  each : @plan.EachPlan,
  of : String,
  turn_of : (@plan.RowKey) -> Guess,
  look_at : (Guess, Known) -> May,
) -> Unit raise @eval.Short {
  let entity = self.rule.step.entity
  guard each.with_new != Some(false) else {
    if self.near.any(entity, said=false) {
      self.ground.saw(OnlyOld, None, None)
    }
    return
  }
  let within = if is_any(of) { None } else { Some((each.within, of)) }
  let seen : Map[@plan.RowKey, Array[Map[String, Holding]]] = Map([])
  let may_be_in = (new : Coming) => {
    new.row.entity == entity &&
    !(new.cells.get(each.within).map(t => t.names()) is Some(Text(id)) &&
    self.ground.same(id, of) == Some(false))
  }
  for new in self.near.made(Leading(entity, each.within, of), may_be_in) {
    let guess = turn_of(new.row)
    // What is made out of a row of a set is told by one of the ways in which that row may come about.
    let new = { ..new, ways: new.ways[:1].to_owned(), }
    let hosts = if new.said {
      guess.found_new(new)
    } else {
      guess.left_new(new)
    }
    let before = seen.get_or_init(new.row, () => [])
    for host in hosts {
      guard !before.contains(host.cells) else { continue }
      before.push(host.cells)
      let may = look_at(guess, host)
      // One that is not among them is nothing to it, and neither is one that it passes by, unless it
      // stands in the way of another.
      if guess.holds(each.where_, entity, host.cells, row=host.row) ==
        Some(false) {
        if !new.said {
          self.ground.saw(NotChosen, None, None)
        }
        continue
      }
      if each.take is None && each.if_none is None && guess.passes_by(host) {
        if new.said {
          guess.arms(may, guess.where_it_holds(each.where_, host, within?))
        } else {
          self.ground.saw(PassedBy, None, None)
        }
        continue
      }
      may.does_(There(host.row), { act: Counts, row: Some(host.row), arm: [], })
      // Whoever makes one of which nothing says that it is first has met the set already: what would
      // become of the row is not asked any more.
      if new.said {
        guess.arms(may, guess.where_it_holds(each.where_, host, within?))
      }
    }
  }
}

///|
/// Whether a condition of this rule may hold of a row of its entity in which these stand, as far as that is told
/// without what has caused the rule.
pub fn may_hold(
  ground : &Ground,
  step : @plan.StepPlan,
  cond : @plan.Ast,
  cells : Map[String, Holding],
) -> Bool {
  Guess::of(ground, step).holds(cond, step.entity, cells) != Some(false)
}

///|
/// The rule by itself, caused by nothing.
fn Guess::of(ground : &Ground, step : @plan.StepPlan) -> Guess {
  {
    ground,
    others: alone(),
    piece: -1,
    rule: { step, payload: false, },
    stand: { event: Kept({ entity: "", id: "", }, Map([])), was: None, },
    only_about: false,
    turn: None,
    own: May::new(),
    near: Near::listed([], []),
    crowds: Map([]),
    ways: Map([]),
    lacks: Ref(false),
  }
}

///|
/// What the decision has handed over, as if a rule had made it: each row by the name it goes by, and what is in it.
pub fn handed(
  ground : &Ground,
  step : @plan.StepPlan,
  rows : Array[(@plan.RowKey, @plan.Cells)],
) -> May {
  let out = May::new()
  let facts = ground.facts()
  let guess = Guess::of(ground, step)
  for one in rows {
    let (key, cells) = one
    let by : Does = { act: Makes(false), row: None, arm: [], }
    out.does_(There(key), by)
    let told = facts.as_handed(key, cells)
    let keys = []
    if facts.limits_of(key.entity) is Some(limits) {
      for i, plan in limits.keys {
        // Handed over in a state in which the key does not hold.
        if plan.while_ is Some((state, all)) &&
          guess.state_of(told, state) is Some(s) &&
          !all.contains(s) {
          continue
        }
        if ground.key_name(key.entity, i, plan, cells) is Some(name) {
          keys.push(Place::Key(key.entity, i, name))
          out.does_(Key(key.entity, i, name), by)
        }
      }
    }
    numbered(ground, out, key.entity, cells)
    out.came.push({
      piece: -1,
      said: false,
      row: key,
      cells: told,
      left: [told],
      keys,
      ways: [[]],
      by: "",
    })
  }
  // One may count for another that is handed over with it.
  for one in rows {
    let (key, cells) = one
    let told = facts.as_handed(key, cells)
    for d in facts.sources.get(key.entity).unwrap_or([]) {
      if guess.holds(d.where_, key.entity, told) != Some(false) {
        guess.push(out, d, told, { act: Makes(false), row: None, arm: [], }, () => {
          [[]]
        })
      }
    }
  }
  out
}

///|
/// Where a rule of the first layer meets what the decision has handed over.
pub fn meets_handed(ground : &Ground, handed : May, may : May) -> Array[Place] {
  let hits = []
  for at, mine in handed.does {
    let bad = (theirs : Array[Does], asks : Bool) => {
      mine
      .iter()
      .any(p => theirs.iter().any(q => !either_way(p.act, q.act, asks)))
    }
    for one in may.done_near(ground, at, all => bad(all, true)) {
      if bad(one.1, may.asked(ground, one.0)) && !hits.contains(one.0) {
        ground.saw(Meets, Some((at, mine[0])), Some((one.0, one.1[0])))
        hits.push(one.0)
      }
    }
  }
  hits
}

///|
/// Where the rows of one set meet. A set has each row once, so what each does to itself is not done to one row by
/// two of them, whatever is known of these rows.
pub fn rows_clash(ground : &Ground, may : May) -> Array[Place] {
  let hits = []
  guard may.each.length() > 1 else { return hits }
  let bad = (mine : Array[Does], its : Array[Does], asks : Bool) => {
    mine.iter().any(p => its.iter().any(q => !either_way(p.act, q.act, asks)))
  }
  let clash = (
    at : Place,
    mine : Array[Does],
    x : Place,
    its : Array[Does],
    asks : Bool,
  ) => {
    if !hits.contains(x) && bad(mine, its, asks) {
      ground.saw(Meets, Some((at, mine[0])), Some((x, its[0])))
      hits.push(x)
    }
  }
  if ground.told_apart() {
    let seen : Map[Place, (Array[Does], Bool)] = Map([])
    for one in may.each {
      for at, all in one.does {
        guard !at.any() else { continue }
        let asks = one.asked(ground, at)
        match seen.get(at) {
          None => seen[at] = (all.copy(), asks)
          Some((before, asked)) => {
            clash(at, before, at, all, asks || asked)
            for d in all {
              if !before.iter().any(b => b.act == d.act) {
                before.push(d)
              }
            }
            seen[at] = (before, asks || asked)
          }
        }
      }
    }
  }
  // Where it cannot be told which place it is, it may be any that another of them speaks of. But each has a
  // row of its own, also where it cannot be told which: what two of them do to their own rows is apart.
  for i, one in may.each {
    for at, mine in one.does {
      guard at.any() || !ground.told_apart() else { continue }
      for j, other in may.each {
        guard i != j && (ground.told_apart() || i < j) else { continue }
        for x, its in other.does {
          if at.is_like(x) &&
            !(at_row(at, one.host) && at_row(x, other.host)) &&
            bad(mine, its, true) &&
            may_be_one(ground, at, x) {
            // If they meet, it is there where the other is, which may be told.
            let asks = one.asked(ground, x) || other.asked(ground, x)
            clash(at, mine, x, its, asks)
          }
        }
      }
    }
  }
  hits
}

///|
/// What it may write into this column of a row that is only made in the layer. None: something of which it cannot be
/// told what it is.
pub fn May::given_to(
  self : May,
  row : @plan.RowKey,
  column : String,
) -> Array[Holding?] {
  let out = []
  for x, all in self.gives {
    if x is Cell(r, c) &&
      c == column &&
      r.entity == row.entity &&
      (r == row || is_any(r.id) || is_any(row.id)) {
      out.append(all)
    }
  }
  out
}
