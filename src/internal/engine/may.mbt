// What a rule may do, told from its declaration: the places it may ask for and those it may write,
// whether its conditions hold this time or not. Of what stands in the rows only that is gone by which
// cannot be another when its turn comes: the columns that never change, and the states that nobody
// before it moves on.

///|
#derive(Eq)
priv enum Act {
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
fn Act::changes(self : Act) -> Bool {
  !(self is (Counts | Takes))
}

///|
/// One of them: of which host it is done, and by which arm.
priv struct Does {
  act : Act
  row : @plan.RowKey?
  arm : Array[@plan.EffectPlan]
}

///|
/// Who has a key once somebody has changed who has it.
priv enum Taker {
  Nobody
  This(@plan.RowKey)
}

///|
/// Which row has the key after this. The row it is done of is not always the one whose key it is: where a row
/// is removed, those that go along leave theirs too. But whoever goes leaves it, and does not take it.
fn Does::takes_it(self : Does) -> Taker {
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
priv struct Holding {
  value : @plan.Value
  lasts : Bool
}

///|
/// Which row, which key or which group it is.
fn Holding::names(self : Holding) -> @plan.Value {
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
fn names_of(cells : Map[String, Holding]) -> @plan.Cells {
  let out : @plan.Cells = Map([])
  for column, told in cells {
    out[column] = told.names()
  }
  out
}

///|
/// A row that may come to be in this layer, which piece makes it, and what is known of it.
priv struct Coming {
  piece : Int32
  /// Whoever makes it is said to come before the one that looks.
  said : Bool
  row : @plan.RowKey
  cells : Map[String, Holding]
  keys : Array[Place]
  /// The pieces that have to have had their turns for it to come about: each has made a row out of what the one
  /// before it has made, and the last one makes this. Each has its turn once, and is among them once.
  through : Array[Int32]
  /// Which arm and which effect of it that is.
  by : String
}

///|
/// What the rows have in common that one effect makes out of others that are new themselves, once there are too
/// many ways for them to come about. It only becomes less.
type Crowds = Map[String, Map[String, Holding]]

///|
/// What a place is asked for, all that asks for it taken together.
priv struct Use {
  /// It is in what tells which row, key or set the rule is about.
  finds : Bool
  /// It tells of the very row it is of whether the arms from this one on are done to it.
  decides : Int32?
  /// It is asked for anything else: a value, another row, which row comes first.
  more : Bool
}

///|
/// For what it is asked just now.
priv enum Purpose {
  Finding
  Deciding(@plan.RowKey, Int32)
  Working
}

///|
priv struct May {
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
  /// What it may write into a cell of a row that is not there yet; `None` where that cannot be told.
  gives : Map[Place, Array[Holding?]]
  /// It could not be looked through: it has to stop by itself when its turn comes.
  lost : Bool
  /// Which row, key or set it is about; empty where that cannot be told.
  mut about : String
  mut host : @plan.RowKey?
  /// The key it finds its row by, where it does. Whichever row that is, it has this key when it is found.
  mut key : Place?
  mut purpose : Purpose
}

///|
fn May::new() -> May {
  {
    asks: Map([]),
    turns: Map([]),
    does: Map([]),
    any_asks: [],
    any_does: [],
    each: [],
    came: [],
    gives: Map([]),
    lost: false,
    about: "",
    host: None,
    key: None,
    purpose: Finding,
  }
}

///|
/// It cannot be told which row, which key or which group.
const ANY : String = "*"

///|
/// Two rows of one set of which nothing can be told but that they are two.
let any_two : Array[String] = ["*1", "*2"]

///|
fn is_any(name : String) -> Bool {
  name.has_prefix(ANY)
}

///|
fn Place::any(self : Place) -> Bool {
  match self {
    There(row) | Cell(row, _) => is_any(row.id)
    Key(_, _, name) | Next(_, _, name) => is_any(name)
  }
}

///|
/// Whether both may be one place, where of one of them it is not known which row it is.
fn Place::like(self : Place, other : Place) -> Bool {
  let same = (a : String, b : String) => a == b || is_any(a) || is_any(b)
  match (self, other) {
    (There(a), There(b)) => a.entity == b.entity && same(a.id, b.id)
    (Cell(a, c), Cell(b, d)) =>
      a.entity == b.entity && c == d && same(a.id, b.id)
    (Key(a, i, x), Key(b, j, y)) => a == b && i == j && same(x, y)
    (Next(a, c, x), Next(b, d, y)) => a == b && c == d && same(x, y)
    _ => false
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
  // Several of a set, or several that it may find, may have come to the same.
  if (one.through is [_, _, ..] || one.row.id.has_prefix(FOR_ALL)) &&
    self.came
    .iter()
    .any(c => {
      c.through == one.through && c.row == one.row && c.cells == one.cells
    }) {
    return
  }
  self.came.push(one)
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
fn May::crowded(self : May, crowds : Crowds, most : Int32) -> Bool {
  let all : Map[String, Map[Array[Int32], Unit]] = Map([])
  for one in self.came {
    if one.through is [_, _, ..] && !crowds.contains(one.by) {
      all.get_or_init(one.by, () => Map([]))[one.through] = ()
    }
  }
  let mut any = false
  for by, ways in all {
    guard ways.length() > most else { continue }
    let mut common : Map[String, Holding]? = None
    for one in self.came {
      guard one.by == by && one.through is [_, _, ..] else { continue }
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
fn May::asked(self : May, at : Place) -> Bool {
  if at.any() {
    return self.asks.iter().any(x => x.0.like(at))
  }
  self.asks.contains(at) || self.any_asks.iter().any(x => x.like(at))
}

///|
/// All it may do to this place.
fn May::done(self : May, at : Place) -> Array[Does] {
  if !at.any() && self.any_does is [] {
    return self.does.get(at).unwrap_or([])
  }
  let out = []
  for one in self.done_near(at) {
    out.append(one.1)
  }
  out
}

///|
/// All it may write into this cell of a new row.
fn May::given(self : May, at : Place) -> Array[Holding?] {
  if !at.any() && self.any_does is [] {
    return self.gives.get(at).unwrap_or([])
  }
  let out = []
  for x, all in self.gives {
    if x.like(at) {
      out.append(all)
    }
  }
  out
}

///|
/// The same, each with the place where the two would meet. Where it cannot be told of one of the two which row it
/// is, but of the other, it is that of the other: whoever asks for a third has nothing to do with it.
fn May::done_near(self : May, at : Place) -> Array[(Place, Array[Does])] {
  let out = []
  if at.any() {
    for x, all in self.does {
      if x.like(at) {
        out.push((x, all))
      }
    }
    return out
  }
  if self.does.get(at) is Some(all) {
    out.push((at, all))
  }
  for x in self.any_does {
    if x.like(at) {
      out.push((at, self.does[x]))
    }
  }
  out
}

///|
/// One piece, looked at before it is done.
priv struct Guess {
  /// The rows as the layer has found them.
  work : Work
  piece : Int32
  call : Call
  stand : Stand
  /// What those before it may write: the entity and the column.
  loose : Map[(String, String), Unit]
  /// The row that has its turn, where something of the same piece is done before: the rows of a set that
  /// have their turns one after the other, and the making of this very row. That it finds done.
  turn : @plan.RowKey?
  /// What this piece may do, as far as that has been told.
  own : May
  /// What any of the others may write that is not said to come after it. It does not find those of
  /// which nothing is said, and yet what it does may come to count for a third only by what they do.
  shifting : Map[(String, String), Unit]
  /// One of those before it may take a row away.
  goes : Bool
  /// The keys that those before it may give to a row or take from it, and which row that is.
  keyed : Array[(Place, Taker)]
  /// What the others may make, those that come after it left out.
  coming : Array[Coming]
  /// Of what it makes itself.
  crowds : Crowds
  /// Every way in which a new row may come about, whoever makes it.
  ways : Map[@plan.RowKey, Array[Array[Int32]]]
  /// What this column of a row that another makes may be after its birth: what whoever makes it writes into it,
  /// and what those write that find it, all but those that come after this one.
  later : (Coming, String) -> Array[Holding?]
  /// Something that has to be read first was not there.
  lacks : Ref[Bool]
}

///|
/// The rows an expression speaks of.
priv struct Spoken {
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
priv struct Known {
  row : @plan.RowKey
  cells : Map[String, Holding]
  /// Where it is a new one, the pieces it has come about through: see `Coming`.
  through : Array[Int32]
}

///|
/// The row as the layer has found it. Where it has not been read yet, it is, and all is looked at once
/// more: what is told must not hang on what happens to have been read.
fn Guess::row(self : Guess, key : @plan.RowKey) -> @plan.Stored? {
  guard !is_any(key.id) && !self.ways.contains(key) else { return None }
  self.work.store.get(key) catch {
    _ => {
      self.lacks.val = true
      None
    }
  }
}

///|
/// The same for one of which something is known. One that is only to come is not looked for: there may be hundreds
/// of these, and the database knows none.
fn Guess::found(self : Guess, one : Known) -> @plan.Stored? {
  guard one.through is [] else { return None }
  self.row(one.row)
}

///|
/// Whether this may have been written by the time its turn comes: by those before it, for another row of the
/// same set, or by the making of the row it is about.
fn Guess::moves(self : Guess, row : @plan.RowKey, column : String) -> Bool {
  self.loose.contains((row.entity, column)) ||
  (
    self.turn is Some(turn) &&
    self.own
    .done(Cell(row, column))
    .iter()
    .any(d => {
      !(d.act is Makes(_)) &&
      (d.row != Some(turn) || turn.id.has_prefix(FOR_ALL))
    })
  )
}

///|
/// What is known of the row with this id.
fn Guess::row_known(self : Guess, row : @plan.RowKey) -> Known {
  match self.row(row) {
    Some(found) => self.known(row, found.cells)
    None => { row, cells: Map([]), through: [], }
  }
}

///|
/// Whether what stands in this column may be gone by to say that two do not meet, as long as nobody before has
/// written it: it never changes, or it is a state. A reference that may be changed is not, though nobody
/// changes it in this dispatch: it tells which row it leads to, and no more. See `Guess::lasts`.
fn Work::may_rule_out(self : Work, row : @plan.RowKey, column : String) -> Bool {
  self.steady(Cell(row, column)) ||
  (
    self.program().entity(row.entity) is Some(entity) &&
    entity.column(column) is Some({ how: State(_), .. })
  )
}

///|
/// What of this row cannot be another when its turn comes.
fn Guess::known(self : Guess, row : @plan.RowKey, cells : @plan.Cells) -> Known {
  let out : Map[String, Holding] = Map([])
  if self.work.program().entity(row.entity) is Some(entity) {
    for column in entity.columns {
      guard cells.get(column.name) is Some(value) else { continue }
      let stays = self.work.steady(Cell(row, column.name)) ||
        (
          (column.how is State(_) || column.ty.points_to() is Some(_)) &&
          !self.moves(row, column.name)
        )
      if stays {
        out[column.name] = {
          value,
          lasts: self.work.may_rule_out(row, column.name),
        }
      }
    }
  }
  { row, cells: out, through: [], }
}

///|
/// What of these stays as it is whatever the others do, `own` being the column it writes itself.
fn Guess::settled_of(
  self : Guess,
  entity : String,
  cells : Map[String, Holding],
  own : String,
) -> Map[String, Holding] {
  guard cells.keys().any(c => c != own && self.shifting.contains((entity, c))) else {
    return cells
  }
  let out : Map[String, Holding] = Map([])
  for column, value in cells {
    if column == own || !self.shifting.contains((entity, column)) {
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
    if self.work.steady(Cell(one.row, column)) || !self.moves(one.row, column) {
      out[column] = value
    }
  }
  { row: one.row, cells: out, through: one.through, }
}

///|
/// A new row that somebody has given the key that is looked for, and that was born with another: once for every
/// way it may have come about. Each piece has its turn once, so what has come about through this very one it
/// does not find.
fn Guess::known_as(self : Guess, row : @plan.RowKey) -> Array[Known] {
  let out = []
  for new in self.coming {
    if new.said && new.row == row && !new.through.contains(self.piece) {
      out.push(self.known_new(new))
    }
  }
  guard out is [] else { return out }
  // Which one it is is known, and nothing else.
  match self.ways.get(row) {
    None => out.push({ row, cells: Map([]), through: [], })
    Some(ways) =>
      for through in ways {
        if !through.contains(self.piece) {
          out.push({ row, cells: Map([]), through, })
        }
      }
  }
  out
}

///|
/// What may be known of a new row of which nothing says that whoever makes it is first. It is not only what it
/// is born with: a rule that makes a row goes on with it, and is done as a whole.
fn Guess::may_be(self : Guess, one : Coming) -> Array[Known] {
  let born = self.known_new(one)
  let mut all = [born.cells]
  for column in born.cells.keys().collect() {
    let values = (self.later)(one, column)
    guard values is [_, ..] else { continue }
    let more = []
    let values = values.map(v => {
      if v is Some({ lasts: true, .. }) {
        v
      } else {
        None
      }
    })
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
  all.map(cells => { ..born, cells, })
}

///|
/// Where there are more ways than these that a new row may be, a column that is changed is not known.
let most_ways : Int32 = 32

///|
/// So the name begins of a row that stands for all that one effect makes out of new ones.
const FOR_ALL : String = "some "

///|
fn Work::lit_of(
  self : Work,
  entity : String,
  column : String,
  value : @plan.Value,
) -> @plan.Lit? {
  guard self.program().entity(entity) is Some(plan) &&
    plan.column(column) is Some(c) else {
    return None
  }
  match value {
    Null => Some(NoValue)
    Int(n) if c.ty.bare() is Int => Some(Int(n))
    Bool(b) => Some(Bool(b))
    Text(s) if c.how is State(_) || c.ty.bare() is OneOf(_) => Some(Choice(s))
    _ => None
  }
}

///|
/// Whether it holds, where that can be told. By whether the very row still counts it is told as by what that asks.
fn Guess::holds(
  self : Guess,
  cond : @plan.Ast,
  entity : String,
  cells : Map[String, Holding],
) -> Bool? {
  let cond = cond.in_full()
  let held = cond.settled(x => {
    match x {
      Cell(Host | Line, { hops: [], column, .. }) =>
        cells
        .get(column)
        .bind(t => t.rules_out())
        .bind(v => self.work.lit_of(entity, column, v))
      Cell(Event, { hops: [], column, .. }) =>
        self
        .cause()
        .bind(at => {
          at.cells
          .get(column)
          .bind(t => t.rules_out())
          .bind(v => self.work.lit_of(at.row.entity, column, v))
        })
      _ => None
    }
  })
  match held {
    Some(Bool(b)) => Some(b)
    _ => None
  }
}

///|
/// **What may be gone by to say that two do not meet**, and nothing else may: what is certain to be so when
/// the turn comes, whatever the numbers happen to be. That is a column that never changes, a value that is
/// written out in the declaration (also where a column is born with it, or is given it later), and a state on
/// which nobody before it moves the row. What another column holds is not: not even where nobody writes it in
/// this dispatch, for with other rows the same rules would be told otherwise. And what has been worked out of
/// such a value goes on being one, in whichever row it is written.
///
/// `Work::may_rule_out` says it of a column, and this of an expression.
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
  if self.work.run.engine.index.derived.get((at.row.entity, column))
    is Some({ formula: Lookup(path), .. }) {
    return self.walk(May::new(), Host, path.hops, Spoken::of(Some(at)))
      is Some(to) &&
      self.cell_lasts(to, path.column)
  }
  at.cells.get(column) is Some(told) && told.lasts
}

///|
/// The row that has caused it. A payload is not among the rows: what it says is another each time.
fn Guess::cause(self : Guess) -> Known? {
  match self.stand.event {
    Caused(key, cells) => Some(self.as_was(key, cells))
    _ => None
  }
}

///|
/// A value that is written out.
fn written(value : @plan.Value) -> Holding {
  { value, lasts: true, }
}

///|
/// A row as it was at some time. It stays what it was then, but of its columns only those that never change
/// say more than that.
fn Guess::as_was(
  self : Guess,
  row : @plan.RowKey,
  cells : @plan.Cells,
) -> Known {
  let out : Map[String, Holding] = Map([])
  for column, value in cells {
    out[column] = { value, lasts: self.work.steady(Cell(row, column)), }
  }
  { row, cells: out, through: [], }
}

///|
/// A row that the decision has handed over. No rule has begun, and so nobody has written it.
fn Work::as_handed(
  self : Work,
  row : @plan.RowKey,
  cells : @plan.Cells,
) -> Map[String, Holding] {
  let out : Map[String, Holding] = Map([])
  for column, value in cells {
    out[column] = { value, lasts: self.may_rule_out(row, column), }
  }
  out
}

///|
/// Everything this asks for.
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
          match (of.me, self.work.by) {
            (Some(me), _) => me.row.id
            (None, Some(by)) => by.id
            (None, None) => ANY
          }
        IdOf(Host) => of.host.map_or(ANY, k => k.row.id)
        IdOf(Line) => of.line.map_or(ANY, k => k.row.id)
        _ => ANY
      }
      let full = ast.in_full()
      if full != ast && who.of is Some(entity) {
        out.ask(There({ entity: entity.name, id, }))
        self.reads(out, full, of)
      } else {
        self.counts(out, who, id)
      }
    }
    HowMany(set) => {
      self.reads(out, set.of, of)
      let any : @plan.RowKey = { entity: set.entity, id: ANY, }
      out.ask(There(any))
      let line : Known = { row: any, cells: Map([]), through: [], }
      self.asks_cell(out, line, set.within)
      self.reads(out, set.where_, { ..of, line: Some(line), })
    }
    _ =>
      for part in ast.parts() {
        self.reads(out, part, of)
      }
  }
}

///|
/// The row of whoever is asked about, or of whoever calls.
fn Guess::mine(self : Guess, entity : String, of : Spoken) -> Known? {
  if of.me is Some(me) && me.row.entity == entity {
    return Some(me)
  }
  guard self.work.by is Some(by) &&
    by.layers.iter().find_first(l => l.of == entity) is Some(layer) else {
    return None
  }
  Some(self.row_known({ entity, id: layer.id, }))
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
    let row : @plan.RowKey = { entity: entity.name, id, }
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
        Given(entity, id, cells) => Some(self.as_was({ entity, id, }, cells))
      }
    Was =>
      match self.stand.was {
        Some(Caused(key, cells) | Kept(key, cells)) =>
          Some(self.as_was(key, cells))
        Some(Given(entity, id, cells)) =>
          Some(self.as_was({ entity, id, }, cells))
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
    at = self.row_known({ entity: hop.to, id, })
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
  guard self.walk(out, row, hops, of) is Some(at) else { return }
  self.asks_cell(out, at, column)
}

///|
fn Guess::asks_cell(
  self : Guess,
  out : May,
  at : Known,
  column : String,
) -> Unit {
  if self.work.run.engine.index.derived.get((at.row.entity, column))
    is Some({ formula: Lookup(path), .. }) {
    self.way(out, Host, path.hops, path.column, Spoken::of(Some(at)))
  } else if !self.work.steady(Cell(at.row, column)) {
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
) -> Unit {
  for d in self.work.run.engine.index.sources.get(row.entity).unwrap_or([]) {
    let valued = match d.formula {
      Count | Lookup(_) => false
      Sum(value) => asks_line(value, column)
      Latest(value~, by~) | Earliest(value~, by~) =>
        asks_line(value, column) || asks_line(by, column)
    }
    guard valued || asks_line(d.where_, column) || d.by == column else {
      continue
    }
    let counted = (cells : Map[String, Holding]) => {
      self.holds(d.where_, row.entity, cells)
    }
    // It counts before and after, or neither.
    if d.by != column {
      let now = counted(to)
      if from.iter().all(c => counted(c) == Some(false)) && now == Some(false) {
        continue
      }
      if !valued {
        let mine = parts(d.where_.in_full()).filter(p => asks_line(p, column))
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
    self.push(out, d, to, by)
    if d.by == column {
      for cells in from {
        self.push(out, d, cells, by)
      }
    }
  }
}

///|
fn Guess::push(
  self : Guess,
  out : May,
  d : @plan.DerivedPlan,
  cells : Map[String, Holding],
  by : Does,
) -> Unit {
  let id = match cells.get(d.by).map(t => t.names()) {
    Some(Text(id)) => id
    Some(Null) => return
    _ => ANY
  }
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
  self.pushes(out, up, d.column, [known], known, by)
}

///|
/// The columns that are the end of this one, and are written with it.
fn Work::tails_of(
  self : Work,
  entity : String,
  column : String,
) -> Array[String] {
  guard self.program().entity(entity) is Some(plan) else { return [] }
  plan.columns
  .filter(c => c.how is Tail(of, _) && of == column)
  .map(c => c.name)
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
  for i, column in [column, ..self.work.tails_of(entity, column)] {
    out.does_(Cell(host.row, column), one)
    if !is_there {
      out.gives_(Cell(host.row, column), if i == 0 { value } else { None })
    }
    self.rekeys(out, host, Some((column, from, to)), true, set, {
      ..one,
      act: Rekeys,
    })
    self.pushes(out, host.row, column, from, to, one)
  }
}

///|
/// The columns an arm writes.
fn Work::written_by(
  self : Work,
  entity : String,
  arm : Array[@plan.EffectPlan],
) -> Array[String] {
  let out = []
  let add = (column : String) => {
    out.push(column)
    out.append(self.tails_of(entity, column))
  }
  for effect in arm {
    match effect {
      Set(cell) | SetIfGiven(cell) => add(cell.column)
      Moves(column~, ..) => add(column)
      Rewrite(columns) => columns.each(add)
      Born(entity=_, _) | Remove => ()
    }
  }
  out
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
  guard self.work.program().limits_of(entity) is Some(limits) else { return }
  let was = match self.found(host) {
    Some(found) => found.cells
    None => names_of(host.cells)
  }
  // Whoever else writes one of these columns may do it first.
  let stays = (column : String) => {
    was.contains(column) && !self.shifting.contains((entity, column))
  }
  let written = self.work.written_by(entity, by.arm)
  for i, plan in limits.keys {
    let mut other = false
    if change is Some((column, from, to)) {
      if plan.columns.contains(column) {
        other = true
      } else if plan.while_ is Some((state, all)) && state == column {
        let inside = (cells : Map[String, Holding]) => {
          match cells.get(state).bind(t => t.rules_out()) {
            Some(Text(s)) => Some(all.contains(s))
            _ => None
          }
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
          @names.key_lock(entity, i, plan, cells).map(name => {
            Place::Key(entity, i, name)
          })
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
  guard then is Apply(effects) else { return }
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
            if self.work.always(
                cell.value,
                self.call.event.kind,
                of=self.call.step.entity,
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
          let was = match host.cells.get(column).bind(t => t.rules_out()) {
            Some(Text(s)) => [s]
            _ => from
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
  if self.work.program().entity(host.row.entity) is Some(entity) {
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
  if self.work.program().entity(entity) is Some(plan) {
    for column in plan.columns {
      if !(column.how is Derived) {
        out.does_(Cell(host.row, column.name), by)
      }
    }
  }
  for d in self.work.run.engine.index.sources.get(entity).unwrap_or([]) {
    if self.holds(d.where_, entity, host.cells) != Some(false) {
      self.push(out, d, host.cells, by)
    }
  }
  for one in self.work.removed_too(entity) {
    let (entity, column) = one
    for row in self.pointing(entity, column, host) {
      self.gone(out, row, by, been)
    }
    // Were it first, one that another makes would go along.
    for one in self.coming {
      if !one.said &&
        one.row.entity == entity &&
        same_id(one.cells.get(column), host.row.id) {
        out.does_(There(one.row), { ..by, act: Counts, })
      }
    }
  }
}

///|
/// Whether this reference may be to the row with this id.
fn same_id(told : Holding?, id : String) -> Bool {
  guard told is Some(told) else { return true }
  told.names() is Text(to) && (to == id || is_any(to) || is_any(id))
}

///|
/// The rows that may point at this one by the time its turn comes, those included that somebody makes.
/// A row never comes to point elsewhere.
fn Guess::pointing(
  self : Guess,
  entity : String,
  column : String,
  of : Known,
) -> Array[Known] {
  let id = of.row.id
  guard !is_any(id) else {
    return [{ row: { entity, id: ANY, }, cells: Map([]), through: [], }]
  }
  let out = []
  // No row of the database points at one that is only to come.
  let there = if of.through is [_, ..] {
    []
  } else {
    self.work.store.children({ entity, column, of: id, }) catch {
      _ => {
        self.lacks.val = true
        []
      }
    }
  }
  for id in there {
    out.push(self.row_known({ entity, id, }))
  }
  for one in self.coming {
    if one.said &&
      one.row.entity == entity &&
      same_id(one.cells.get(column), id) {
      out.push(self.known_new(one))
    }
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
  let cell = { ..cell, value: cell.value.in_full(), }
  guard self.sure([cell.value], of) else { return None }
  let mut plain = true
  cell.value.walk(x => {
    if x
      is (Newborn(_)
      | HowMany(_)
      | Beside(_)
      | IsLive(_, _)
      | Cell(After, _)
      | IdOf(After)
      | Held(_)) {
      plain = false
    }
    // It may be one row or another.
    if x is IdOf(Host) && of.host is Some(host) && is_any(host.row.id) {
      plain = false
    }
  })
  guard plain else { return None }
  let at = of.host.map(h => {
    if self.found(h) is Some(_) {
      At::Row(h.row)
    } else {
      Given(h.row.entity, h.row.id, names_of(h.cells))
    }
  })
  let eyes = {
    ..self.work.eyes(event=self.stand.event, was?=self.stand.was, hint=true),
    host: at,
  }
  Some({
    value: self.work.cell(entity, cell, eyes),
    // Such a column is one that may be gone by, whatever it was given.
    lasts: self.work.may_rule_out({ entity, id: ANY, }, cell.column) ||
    self.lasts(cell.value, of),
  }) catch {
    NotRead(_, _) as error => raise error
    _ => None
  }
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
  if self.work.program().entity(entity) is Some(plan) {
    for column in plan.columns {
      guard !cells.iter().any(c => c.column == column.name) else { continue }
      match column.how {
        Kept(Ok(value)) => known[column.name] = written(value)
        Kept(Err(_)) => known[column.name] = written(Null)
        Caller(kind) =>
          if self.work.by is Some(by) &&
            by.layers.iter().find_first(l => l.of == kind || l.name == kind)
            is Some(layer) {
            known[column.name] = written(Text(layer.id))
          }
        _ => ()
      }
    }
  }
  // A row that it has made itself and goes on with is of the same turn.
  let through = match of.host {
    Some({ through: [.., last] as all, .. }) if last != self.piece =>
      [..all, self.piece]
    Some({ through: [_, ..] as all, .. }) => all
    _ => [self.piece]
  }
  let crowd = if through is [_, _, ..] { self.crowds.get(way) } else { None }
  if crowd is Some(common) {
    in_common(common, known)
    in_common(known, common)
  }
  let names = names_of(known)
  let keys = []
  let host = of.host.map_or("", h => ".\{h.row.id}")
  let all = "\{FOR_ALL}\{self.piece}\{way}"
  let mut ids = match (crowd, self.call.step.host) {
    (None, _) => ["born \{self.piece}\{host}\{way}"]
    // Of a set each row may have made one: that there are two is told all the same.
    (Some(_), Each(_)) => ["\{all} 1", "\{all} 2"]
    (Some(_), _) => [all]
  }
  if self.work.program().limits_of(entity) is Some(limits) {
    for i, plan in limits.keys {
      // Born in a state in which the key does not hold.
      if plan.while_ is Some((state, all)) &&
        known.get(state).bind(t => t.rules_out()) is Some(Text(s)) &&
        !all.contains(s) {
        continue
      }
      if plan.columns.iter().all(c => known.contains(c)) {
        if @names.key_lock(entity, i, plan, names) is Some(name) {
          if keys is [] {
            ids = ["key \{i} \{name}"]
          }
          keys.push(Place::Key(entity, i, name))
        }
      } else {
        keys.push(Place::Key(entity, i, ANY))
      }
    }
  }
  let takes = sought is Some(at) && keys.iter().any(k => k.like(at))
  let by : Does = { act: Makes(takes), row: of.host.map(h => h.row), arm, }
  self.work.numbered(out, entity, names)
  let rows = ids.map(id => @plan.RowKey::{ entity, id, })
  for row in rows {
    out.does_(There(row), by)
  }
  for key in keys {
    out.does_(key, by)
  }
  if self.work.program().entity(entity) is Some(plan) {
    for column in plan.columns {
      if !(column.how is Derived) {
        for row in rows {
          out.does_(Cell(row, column.name), by)
        }
      }
    }
  }
  for d in self.work.run.engine.index.sources.get(entity).unwrap_or([]) {
    if self.holds(d.where_, entity, known) != Some(false) {
      self.push(out, d, known, by)
    }
  }
  let all = rows.map(row => Coming::{
    piece: self.piece,
    said: false,
    row,
    cells: known,
    keys,
    through: if crowd is Some(_) {
      [self.piece]
    } else {
      through
    },
    by: way,
  })
  for one in all {
    out.comes(one)
  }
  all[0]
}

///|
/// The numbers a new row is given are counted on from those of its group: whoever is second gets
/// another. `cells`: what is known of it.
fn Work::numbered(
  self : Work,
  out : May,
  entity : String,
  cells : @plan.Cells,
) -> Unit {
  guard self.program().limits_of(entity) is Some(limits) else { return }
  for one in limits.sequences {
    let (column, group) = one
    out.does_(Next(entity, column, group_of(group, cells)), {
      act: Sets,
      row: None,
      arm: [],
    })
  }
}

///|
/// The group a row belongs to by which this is known of it.
fn group_of(group : Array[String], cells : @plan.Cells) -> String {
  if group.iter().all(c => cells.contains(c)) {
    group_name(group, cells)
  } else {
    ANY
  }
}

///|
fn group_name(group : Array[String], cells : @plan.Cells) -> String {
  "of " + group.map(c => @names.spelled(cells.get(c).unwrap_or(Null))).join("")
}

///|
/// All that may become of this host.
fn Guess::arms(self : Guess, out : May, host : Known) -> Unit raise @eval.Short {
  let of = Spoken::of(Some(host))
  let before = out.purpose
  for i, arm in self.call.step.arms {
    out.purpose = Deciding(host.row, i)
    let holds = match arm.if_ {
      Always | Otherwise => Some(true)
      When(cond) => {
        self.reads(out, cond, of)
        self.holds(cond, host.row.entity, host.cells)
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
    self.effects(out, arm.then, Some(host), ".\{i}")
    if holds == Some(true) {
      break
    }
  }
  out.purpose = before
}

///|
/// Whether the rule does nothing to such a row, and refuses nothing.
fn Guess::passes_by(self : Guess, host : Known) -> Bool {
  for arm in self.call.step.arms {
    let holds = match arm.if_ {
      Always | Otherwise => Some(true)
      When(cond) => self.holds(cond, host.row.entity, host.cells)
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
fn Guess::look(self : Guess) -> May raise @eval.Short {
  let out = May::new()
  let step = self.call.step
  let entity = step.entity
  let none = self.work.eyes(
    event=self.stand.event,
    was?=self.stand.was,
    hint=true,
  )
  let any : Known = { row: { entity, id: ANY, }, cells: Map([]), through: [], }
  let row_of = (id : String) => {
    let key : @plan.RowKey = { entity, id, }
    self.work.store.get(key).map(found => self.known(key, found.cells))
  }
  let nobody = Spoken::of(None)
  let by_id = (ast : @plan.Ast, id : @plan.Value, missing : @plan.ThenPlan?) => {
    if !self.sure([ast], nobody) {
      out.ask(There(any.row))
      self.arms(out, any)
    } else if id is Text(id) {
      out.ask_host({ entity, id, })
      out.host = Some({ entity, id, })
      out.about = "row \{id}"
      match row_of(id) {
        Some(host) => {
          self.arms(out, host)
          guard self.goes else { return }
        }
        None => ()
      }
    }
    if missing is Some(then) {
      self.effects(out, then, None, ".missing")
    }
  }
  // The rows that have this key or may come to have it, and whether there is none for certain.
  let by_key = (key : Int32, cells : Array[@plan.CellPlan]) => {
    for cell in cells {
      self.reads(out, cell.value, nobody)
    }
    out.purpose = Working
    guard self.sure(cells.map(c => c.value), nobody) else {
      out.ask(Key(entity, key, ANY))
      out.ask(There(any.row))
      return ([any], true)
    }
    let of = self.work.cells(entity, cells, none)
    let plan = self.work.store.key_plan(entity, key)
    guard @names.key_lock(entity, key, plan, of) is Some(name) else {
      return ([], true)
    }
    let at = Place::Key(entity, key, name)
    out.ask(at)
    out.key = Some(at)
    out.about = "key \{name}"
    let hosts = []
    for id in self.work.store.with_key(entity, key, of) {
      if row_of(id) is Some(host) {
        out.ask_host(host.row)
        hosts.push(host)
      }
    }
    let mut free = hosts is [] || self.goes
    for one in self.keyed {
      if one.0.like(at) {
        free = true
        if one.1 is Nobody {
          continue
        }
        let found = match one.1 {
          This(row) if !is_any(row.id) =>
            match self.row(row) {
              Some(found) => [self.known(row, found.cells)]
              None => self.known_as(row)
            }
          _ => [any]
        }
        for host in found {
          if !hosts
            .iter()
            .any(h => h.row == host.row && h.through == host.through) {
            out.ask_host(host.row)
            hosts.push(host)
          }
        }
      }
    }
    // What one makes of which nothing says that it is first, is not there to be found.
    for one in self.coming {
      if one.said &&
        !one.through.contains(self.piece) &&
        one.row.entity == entity &&
        one.keys.iter().any(k => k.like(at)) {
        out.ask_host(one.row)
        let host = self.known_new(one)
        if !hosts
          .iter()
          .any(h => {
            h.row == host.row &&
            h.cells == host.cells &&
            h.through == host.through
          }) {
          hosts.push(host)
        }
      }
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
      by_id(ast, @eval.value(ast, none), missing)
    }
    At(ByMaybe(ast, none=then, missing~)) => {
      self.reads(out, ast, nobody)
      let id = @eval.value(ast, none)
      if id is Null || !self.sure([ast], nobody) {
        self.effects(out, then, None, ".nobody")
      }
      by_id(ast, id, missing)
    }
    At(OwnRow) => {
      let id = self.stand.event.id()
      out.ask_host({ entity, id, })
      out.host = Some({ entity, id, })
      out.about = "row \{id}"
      if row_of(id) is Some(host) {
        self.arms(out, host)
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
        if aside.does.iter().any(x => x.1.iter().any(d => d.act is Makes(true))) {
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
        guess.arms(out, guess.known_new(one))
      } else {
        takes(key)
      }
      for host in hosts {
        self.arms(out, host)
      }
    }
    Each(each) => self.look_through(out, each, none)
  }
  out
}

///|
fn Guess::look_through(
  self : Guess,
  out : May,
  each : @plan.EachPlan,
  none : Eyes,
) -> Unit raise @eval.Short {
  let step = self.call.step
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
    if guess.holds(each.where_, entity, host.cells) != Some(false) {
      guess.arms(may, host)
    }
  }
  if self.sure([each.of], nobody) {
    guard @eval.value(each.of, none) is Text(of) else { return }
    out.purpose = Working
    out.ask(There({ entity: each.anchor, id: of, }))
    out.about = "of \{of}"
    guard self.work.store.get({ entity: each.anchor, id: of, }) is Some(_) else {
      return
    }
    for id in self.work.store.children({ entity, column: each.within, of, }) {
      let key : @plan.RowKey = { entity, id, }
      if each.with_new == Some(false) && self.work.made.contains(key) {
        continue
      }
      if self.work.store.get(key) is Some(found) {
        let guess = turn_of(key)
        one(guess, guess.known(key, found.cells))
      }
    }
    self.look_at_new(each, of, turn_of, look_at)
  } else {
    self.look_at_new(each, ANY, turn_of, look_at)
    for id in any_two {
      let row : @plan.RowKey = { entity, id, }
      one(turn_of(row), { row, cells: Map([]), through: [], })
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
  let entity = self.call.step.entity
  guard each.with_new != Some(false) else { return }
  let seen : Map[@plan.RowKey, Array[Map[String, Holding]]] = Map([])
  for new in self.coming {
    guard new.row.entity == entity else { continue }
    match new.cells.get(each.within).map(t => t.names()) {
      Some(Text(id)) if !is_any(of) && id != of => continue
      _ => ()
    }
    let guess = turn_of(new.row)
    let hosts = if new.said {
      [guess.known_new(new)]
    } else {
      guess.may_be(new)
    }
    let before = seen.get_or_init(new.row, () => [])
    for host in hosts {
      guard !before.contains(host.cells) else { continue }
      before.push(host.cells)
      let may = look_at(guess, host)
      // One that is not among them is nothing to it, and neither is one that it passes by, unless it
      // stands in the way of another.
      if guess.holds(each.where_, entity, host.cells) == Some(false) {
        continue
      }
      if each.take is None && each.if_none is None && guess.passes_by(host) {
        if new.said {
          guess.arms(may, host)
        }
        continue
      }
      may.does_(There(host.row), { act: Counts, row: Some(host.row), arm: [], })
      // Whoever makes one of which nothing says that it is first has met the set already: what would
      // become of the row is not asked any more.
      if new.said {
        guess.arms(may, host)
      }
    }
  }
}

///|
/// The rows a decision has handed over, before any rule has begun. The first rules do not find them:
/// they go by what the decision went by. So none of them changes such a row, and what it counts for is
/// told by what it is born with.
fn Work::handed(self : Work, step : @plan.StepPlan) -> May {
  let out = May::new()
  let guess : Guess = {
    work: self,
    piece: -1,
    call: {
      step,
      event: { node: 0, kind: Start, row: None, cells: Map([]), },
      place: 0,
      row: None,
      rank: None,
      line: None,
    },
    stand: { event: Kept({ entity: "", id: "", }, Map([])), was: None, },
    loose: Map([]),
    turn: None,
    own: May::new(),
    shifting: Map([]),
    goes: false,
    keyed: [],
    coming: [],
    crowds: Map([]),
    ways: Map([]),
    later: (_, _) => [],
    lacks: Ref(false),
  }
  for key, _ in self.made {
    guard self.store.now.get(key) is Some(Some(row)) else { continue }
    let by : Does = { act: Makes(false), row: None, arm: [], }
    out.does_(There(key), by)
    let keys = []
    if self.program().limits_of(key.entity) is Some(limits) {
      for i, plan in limits.keys {
        if plan.holds_in(row.cells) &&
          @names.key_lock(key.entity, i, plan, row.cells) is Some(name) {
          keys.push(Place::Key(key.entity, i, name))
          out.does_(Key(key.entity, i, name), by)
        }
      }
    }
    self.numbered(out, key.entity, row.cells)
    let told = self.as_handed(key, row.cells)
    for d in self.run.engine.index.sources.get(key.entity).unwrap_or([]) {
      if guess.holds(d.where_, key.entity, told) != Some(false) {
        guess.push(out, d, told, by)
      }
    }
    out.came.push({
      piece: -1,
      said: false,
      row: key,
      cells: told,
      keys,
      through: [],
      by: "",
    })
  }
  out
}

///|
/// Where a rule of the first layer meets what a decision has handed over.
fn Work::meets_handed(self : Work, handed : May, may : May) -> Array[Place] {
  let hits = []
  for at, mine in handed.does {
    let theirs = may.done(at)
    guard theirs is [_, ..] else { continue }
    let asks = may.asked(at)
    if mine
      .iter()
      .any(p => theirs.iter().any(q => !self.either_way(at, p.act, q.act, asks))) {
      hits.push(at)
    }
  }
  hits
}

///|
/// Where the rows of one set meet, when nothing says which of them is first.
fn Work::rows_clash(self : Work, may : May) -> Array[Place] {
  let hits = []
  guard may.each.length() > 1 else { return hits }
  let clash = (at : Place, mine : Array[Act], its : Array[Act], asks : Bool) => {
    if !hits.contains(at) &&
      mine
      .iter()
      .any(p => its.iter().any(q => !self.either_way(at, p, q, asks))) {
      hits.push(at)
    }
  }
  let seen : Map[Place, (Array[Act], Bool)] = Map([])
  for one in may.each {
    for at, all in one.does {
      guard !at.any() else { continue }
      let asks = one.asked(at)
      let acts = all.map(d => d.act)
      match seen.get(at) {
        None => seen[at] = (acts, asks)
        Some((before, asked)) => {
          clash(at, before, acts, asks || asked)
          for act in acts {
            if !before.contains(act) {
              before.push(act)
            }
          }
          seen[at] = (before, asks || asked)
        }
      }
    }
  }
  // Where it cannot be told which place it is, it may be any that another of them speaks of. But each has a
  // row of its own, also where it cannot be told which: what two of them do to their own rows is apart.
  for i, one in may.each {
    for at in one.any_does {
      let mine = one.does[at].map(d => d.act)
      for j, other in may.each {
        guard i != j else { continue }
        for x, all in other.does {
          if x.like(at) && !(at_row(at, one.host) && at_row(x, other.host)) {
            // If they meet, it is there where the other is, which may be told.
            clash(x, mine, all.map(d => d.act), one.asked(x) || other.asked(x))
          }
        }
      }
    }
  }
  hits
}

///|
/// Whether the place is a cell of that row, or whether that row is there.
fn at_row(at : Place, row : @plan.RowKey?) -> Bool {
  guard row is Some(row) else { return false }
  match at {
    Cell(r, _) | There(r) => r == row
    _ => false
  }
}
