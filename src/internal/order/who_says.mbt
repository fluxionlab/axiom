// Whose word it is which of two rules is first. A turn is given by the pen of an entity (`in_turn`), and a rule may have
// one from each of several. What two rules have to do with each other is a column, a key, a number or a row of some
// entity; and it is for the pen of that entity, and for no other, to say who is first there. Of a computed column it is
// for the pen of the row it stands in, and for that of the rows that move it. So whoever binds the rules cannot put them in
// an order at the rows of somebody else by giving both a turn at his own.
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
/// What two rules of one layer have to do with each other.
pub(all) struct Between {
  /// All of which one may write what the other writes or goes by. Empty where they are nothing to each other.
  kinds : Array[Kind]
  /// The pens that have given both a turn, as they are written.
  pens : Array[String]
  /// Those of them that have a say in any of these.
  count : Array[String]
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
    let whose = facts.whose(kind)
    !self.count.iter().any(pen => has_a_say(whose, pen))
  })
}

///|
fn has_a_say(whose : Array[String], pen : String) -> Bool {
  whose.contains(pen) || pen == @plan.ANYBODY
}

///|
/// `x`, `y`: what each may do.
pub fn Facts::between(
  self : Facts,
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  x : May,
  y : May,
) -> Between {
  let kinds : Array[Kind] = []
  let writes = (d : Does) => d.act.changes()
  let look = (x : May, y : May) => {
    for at, mine in x.does {
      let kind = at.kind()
      guard !kinds.contains(kind) else { continue }
      if (
          mine.iter().any(writes) &&
          y.asks.iter().any(other => other.0.kind() == kind)
        ) ||
        y.does
        .iter()
        .any(other => {
          other.0.kind() == kind &&
          mine
          .iter()
          .any(p => other.1.iter().any(q => !either_way(p.act, q.act, true)))
        }) {
        kinds.push(kind)
      }
    }
  }
  look(x, y)
  look(y, x)
  let pens = a.turns.map(t => t.pen).filter(pen => b.turn_of(pen) is Some(_))
  let count = pens.filter(pen => {
    kinds.iter().any(kind => has_a_say(self.whose(kind), pen))
  })
  { kinds, pens, count, }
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
