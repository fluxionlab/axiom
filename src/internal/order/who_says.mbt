// Whose word it is which of two rules is first. A turn is given by the pen of an entity (`in_turn`), and a rule may have
// one from each of several. What two rules have to do with each other is a column, a key, a number or a row of some
// entity; and it is for the pen of that entity, and for no other, to say who is first there. Of a computed column it is
// for the pen of the row it stands in, and for that of the rows that move it. So whoever binds the rules cannot put them in
// an order at the rows of somebody else by giving both a turn at his own.
//
// Two that may both refuse, and else have nothing to do with each other, are put in order by whoever has a say in what
// both go by: which of them is first is which refusal is told.
//
// Of two rules only the turns count that one pen has given to both, where that pen has a say in something that both have
// to do with. The places that two pens have given are never compared. All that count have to say the same.
//
// All of it is told by what is declared, when an application is opened, and laid down for each layer in a few numbers: then
// a dispatch has nothing to ask but where its turns stand.

///|
/// What two rules may both have to do with, whichever row it is.
#derive(Eq, Hash, Debug)
pub(all) enum Kind {
  There(String)
  Cell(String, String)
  /// The entity, and which of its keys.
  Key(String, Int32)
  Next(String, String)
}

///|
/// Two places are like each other where they are of one kind: see `Place::is_like`.
pub fn Place::kind(self : Place) -> Kind {
  match self {
    There(row) => There(row.entity)
    Cell(row, column) => Cell(row.entity, column)
    Key(entity, key, _) => Key(entity, key)
    Next(entity, column, _) => Next(entity, column)
  }
}

///|
/// Whose pens have a say in who is first there: that of the entity it is of. A computed column is moved by whoever makes
/// a row that counts for it or changes one, and those of such rows have a say as well, however far down they are.
pub fn Facts::whose(self : Facts, kind : Kind) -> Array[String] {
  let (entity, column) = match kind {
    There(entity) | Key(entity, _) | Next(entity, _) => return [entity]
    Cell(entity, column) => (entity, column)
  }
  let out = [entity]
  let seen = [(entity, column)]
  for i = 0; i < seen.length(); i = i + 1 {
    guard self.derived.get(seen[i]) is Some(d) else { continue }
    let add = (entity : String, column : String) => {
      if !out.contains(entity) {
        out.push(entity)
      }
      if !seen.contains((entity, column)) {
        seen.push((entity, column))
      }
    }
    add(d.source, d.by)
    let from = match d.formula {
      Count => [d.where_]
      Sum(value) => [d.where_, value]
      Latest(value~, by~) | Earliest(value~, by~) => [d.where_, value, by]
      Lookup(path) => [d.where_, Cell(Line, path)]
    }
    for ast in from {
      ast.walk(x => {
        guard x is Cell(Line, path) else { return }
        let mut at = d.source
        for hop in path.hops {
          at = hop.to
        }
        // One further on moves nothing where nothing can become of it.
        if path.hops is [] || !self.steady(at, path.column) {
          add(at, path.column)
        }
      })
    }
  }
  out
}

///|
/// Of which kinds one may write and go by something, whichever rows these are.
pub struct Touches {
  /// How it writes them: see `way_of`.
  priv writes : Map[Kind, Array[Int32]]
  priv asks : Map[Kind, Unit]
}

///|
pub fn Touches::none() -> Touches {
  { writes: Map([]), asks: Map([]), }
}

///|
/// What this one may do counts as well.
pub fn Touches::add(self : Touches, may : May) -> Unit {
  for at, all in may.does {
    let ways = self.writes.get_or_init(at.kind(), () => [])
    for one in all {
      let way = way_of(one.act)
      if !ways.contains(way) {
        ways.push(way)
      }
    }
  }
  for at, _ in may.asks {
    self.asks[at.kind()] = ()
  }
}

///|
/// Two that do something in the same one of the first three ways go well together, whoever is first and whatever they go
/// by (`either_way`). Of the others that cannot be told by this.
fn way_of(act : Act) -> Int32 {
  match act {
    Counts => 0
    Makes(false) | Rekeys => 1
    Takes => 2
    _ => 3
  }
}

///|
/// What both have to do with: what one of them writes and the other goes by, or both write.
pub fn Touches::shared(self : Touches, other : Touches) -> Array[Kind] {
  let out = []
  let look = (one : Touches, other : Touches) => {
    for kind, ways in one.writes {
      guard !out.contains(kind) else { continue }
      let read = other.asks.contains(kind) &&
        ways.iter().any(way => way is (1 | 3))
      if read ||
        (
          other.writes.get(kind) is Some(others) &&
          ways.iter().any(p => others.iter().any(q => p != q || p == 3))
        ) {
        out.push(kind)
      }
    }
  }
  look(self, other)
  look(other, self)
  out
}

///|
/// All that two rows of the set that this one goes through may have to do with each other. What each does with itself alone
/// is no affair of the others.
pub fn May::shared_by_rows(self : May) -> Array[Kind] {
  let touches = Touches::none()
  touches.add(self)
  let further = Map([])
  let look = (at : Place, own : Bool) => if !own { further[at.kind()] = () }
  for one in self.each {
    for at, _ in one.does {
      look(at, at_row(at, one.host))
    }
    for at, _ in one.asks {
      look(at, at_row(at, one.host))
    }
  }
  touches.shared(touches).filter(kind => further.contains(kind))
}

///|
/// All that both go by.
pub fn Touches::both_ask(self : Touches, other : Touches) -> Array[Kind] {
  self.asks.keys().filter(kind => other.asks.contains(kind)).collect()
}

///|
/// Whether it says of any case that all is refused.
pub fn may_refuse(step : @plan.StepPlan) -> Bool {
  step.host is (Each({ missing: Some(_), .. }) | Each({ if_none: Some(_), .. })) ||
  step
  .branches()
  .iter()
  .any(branch => {
    match branch.1 {
      Refuse(_) => true
      Apply(effects) =>
        effects.iter().any(e => e is Moves(or_refuse=Some(_), ..))
      Skip(_) => false
    }
  })
}

///|
/// What two rules of one layer have to do with each other, and who has a say in which of them is first.
pub(all) struct Between {
  /// All of which one may write what the other writes or goes by; of two that only may both refuse, what both go by. Empty
  /// where they are nothing to each other.
  kinds : Array[Kind]
  /// The pens that have given both a turn, as they are written.
  pens : Array[String]
  /// Those of them that have a say in any of these.
  count : Array[String]
}

///|
/// `kinds`: what they have to do with each other.
pub fn Facts::says_of(
  self : Facts,
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  kinds : Array[Kind],
) -> Between {
  let pens = a.turns.map(t => t.pen).filter(pen => b.turn_of(pen) is Some(_))
  let count = pens.filter(pen => kinds.iter().any(k => self.has_a_say(pen, k)))
  { kinds, pens, count, }
}

///|
/// Whether it is for this pen to say who is first there.
pub fn Facts::has_a_say(self : Facts, pen : String, kind : Kind) -> Bool {
  pen == @plan.ANYBODY || self.whose(kind).contains(pen)
}

///|
/// The two turns that tell which of the two is first, where one that counts has given both one.
pub fn Between::turns(
  self : Between,
  a : @plan.StepPlan,
  b : @plan.StepPlan,
) -> (@plan.LinePlan, @plan.LinePlan)? {
  guard self.count is [pen, ..] &&
    a.turn_of(pen) is Some(x) &&
    b.turn_of(pen) is Some(y) else {
    return None
  }
  Some((x, y))
}

///|
/// Which of these none of those that count has a say in: there it is not said who is first, whatever they have given.
pub fn Between::left_out(self : Between, facts : Facts) -> Array[Kind] {
  self.kinds.filter(kind => {
    !self.count.iter().any(pen => facts.has_a_say(pen, kind))
  })
}

///|
/// Where the turns of one rule stand in its layer.
#derive(Debug)
pub(all) struct Seat {
  place : Int32
  /// Those of one place that go by what can be compared have the same; -1 where one is not even put in order with itself, being
  /// done for another cause.
  strand : Int32
  by : Array[(@plan.Ast, Bool)]
}

///|
/// Who is first in one layer, as far as it is said by those that have a say.
pub struct Seats {
  priv seats : Map[String, Seat]
  /// Of these two it is not said, though the numbers would tell it: each has its number for the sake of others.
  priv apart : Map[(String, String), Unit]
}

///|
/// Why what the pens say is no order.
#derive(Debug)
pub(all) enum Against {
  /// Of these two rules the two pens do not say the same.
  Pens(String, String, String, String)
  /// This one goes by one thing among some and by another among others, by the turns these two pens have given it.
  By(String, String, String)
  /// Each of these is said to come before the next, and the last before the first.
  Round(Array[String])
}

///|
pub fn Seats::none() -> Seats {
  { seats: Map([]), apart: Map([]), }
}

///|
/// None where nothing is said of when it comes.
pub fn Seats::get(self : Seats, rule : String) -> Seat? {
  self.seats.get(rule)
}

///|
/// Whether the first may find what the second has done, by what is said of the two: at one place it is told only by what each
/// goes by.
pub fn Seats::may_find(self : Seats, rule : String, by : String) -> Bool {
  self.get(rule) is Some(seat) &&
  self.get(by) is Some(before) &&
  before.place <= seat.place &&
  !self.apart(rule, by)
}

///|
/// Whether it is not said of the two, though their numbers would tell it.
pub fn Seats::apart(self : Seats, a : String, b : String) -> Bool {
  self.apart.contains((a, b))
}

///|
/// Whether the numbers alone tell it of every two.
pub fn Seats::even(self : Seats) -> Bool {
  self.apart.is_empty()
}

///|
/// How the first of two turns stands to the second: below nought where it comes first. Where they stand at one place,
/// what each goes by.
fn sign(x : @plan.LinePlan, y : @plan.LinePlan) -> Int32 {
  let c = x.place.compare(y.place)
  if c < 0 {
    -1
  } else if c > 0 {
    1
  } else {
    0
  }
}

///|
/// Lays down where the rules of a layer stand. `rules`: each once, in the order in which they are written. `between`: of
/// two of them that may both come of one dispatch, and of one that may be done for two causes.
///
/// Those that stand at one place, or are joined by others that do, are a class, and each class has a number: that of a
/// class comes before that of another where it is said of any of theirs. So the numbers tell of every two of which it is
/// said, and never the other way round. They tell it of others as well. Where these are nothing to each other that comes
/// to the same; else the two are `apart`.
pub fn Seats::of(
  rules : Array[@plan.StepPlan],
  between : (Int32, Int32) -> Between?,
) -> (Seats, Array[Against]) {
  let n = rules.length()
  let wrong = []
  let class = Array::makei(n, i => i)
  let root = (i : Int32) => {
    let mut i = i
    while class[i] != i {
      i = class[i]
    }
    i
  }
  let befores : Array[(Int32, Int32)] = []
  let by : Array[(Array[(@plan.Ast, Bool)], String)?] = Array::make(n, None)
  let goes_by = (i : Int32, line : @plan.LinePlan, pen : String) => {
    match by[i] {
      None => by[i] = Some((line.by, pen))
      Some((before, other)) =>
        if before != line.by {
          wrong.push(By(rules[i].name, other, pen))
        }
    }
  }
  let seated = Array::make(n, false)
  let unsaid = []
  for i in 0..<n {
    for j in i..<n {
      guard between(i, j) is Some(b) && !(b.kinds is []) else { continue }
      guard b.turns(rules[i], rules[j]) is Some((x, y)) else {
        unsaid.push((i, j))
        continue
      }
      seated[i] = true
      seated[j] = true
      let c = sign(x, y)
      for pen in b.count[1:] {
        guard rules[i].turn_of(pen) is Some(p) &&
          rules[j].turn_of(pen) is Some(q) else {
          continue
        }
        if sign(p, q) != c || (c == 0 && (p.by != x.by || q.by != y.by)) {
          wrong.push(Pens(rules[i].name, rules[j].name, b.count[0], pen))
          break
        }
      }
      if c < 0 {
        befores.push((i, j))
      } else if c > 0 {
        befores.push((j, i))
      } else if level(x, y) is Some(_) {
        unsaid.push((i, j))
      } else {
        goes_by(i, x, b.count[0])
        goes_by(j, y, b.count[0])
        class[root(j)] = root(i)
      }
    }
  }
  // The classes that none is before any more get their numbers, those first that are given the least place.
  let least = Array::make(n, 0x7fffffff)
  let waits = Array::make(n, 0)
  let after : Array[Array[Int32]] = Array::makei(n, _ => [])
  for one in befores {
    let (i, j) = (root(one.0), root(one.1))
    after[i].push(j)
    waits[j] += 1
  }
  let mut left = 0
  for i in 0..<n {
    if seated[i] {
      for turn in rules[i].turns {
        if turn.line.place < least[root(i)] {
          least[root(i)] = turn.line.place
        }
      }
      if root(i) == i {
        left += 1
      }
    }
  }
  let number = Array::make(n, -1)
  let mut next = 0
  while left > 0 {
    let mut first = -1
    for i in 0..<n {
      if seated[i] &&
        root(i) == i &&
        number[i] < 0 &&
        waits[i] == 0 &&
        (first < 0 || least[i] < least[first]) {
        first = i
      }
    }
    if first < 0 {
      let stuck = (i : Int32) => {
        seated[i] && number[root(i)] < 0 && after_itself(root(i), after)
      }
      let names = []
      for i in 0..<n {
        if stuck(i) {
          names.push(rules[i].name)
        }
      }
      wrong.push(Round(names))
      break
    }
    number[first] = next
    next += 1
    left -= 1
    for j in after[first] {
      waits[j] -= 1
    }
  }
  let out = Seats::none()
  if wrong is [_, ..] {
    return (out, wrong)
  }
  let alone = unsaid
    .filter(one => one.0 == one.1 && by[one.0] is None)
    .map(one => one.0)
  for i, rule in rules {
    guard seated[i] else { continue }
    out.seats[rule.name] = {
      place: number[root(i)],
      strand: if alone.contains(i) {
        -1
      } else {
        root(i)
      },
      by: by[i].map_or([], one => one.0),
    }
  }
  for one in unsaid {
    let (i, j) = one
    if seated[i] && seated[j] && !(i == j && alone.contains(i)) {
      out.apart[(rules[i].name, rules[j].name)] = ()
      out.apart[(rules[j].name, rules[i].name)] = ()
    }
  }
  (out, wrong)
}

///|
/// Whether one comes back to itself by way of those that come after it.
fn after_itself(i : Int32, after : Array[Array[Int32]]) -> Bool {
  let left = after[i].copy()
  let seen : Map[Int32, Unit] = Map([])
  while left.pop() is Some(j) {
    if j == i {
      return true
    }
    if !seen.contains(j) {
      seen[j] = ()
      left.append(after[j])
    }
  }
  false
}
