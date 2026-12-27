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
/// Whose pens have a say where.
pub struct Owners {
  /// Of each computed column the entities by whose rows it is moved.
  priv moved_by : Map[@plan.Kind, Array[String]]
  /// The entities whose rows stand for others: of which entity those are, and the column that tells how many there are.
  priv stand : Map[String, (String, @plan.Kind)]
}

///|
/// `all`: whatever may be done, by any rule and any decision.
pub fn Owners::new(
  program : @plan.Program,
  all : Array[@plan.Touches],
) -> Owners {
  let moved_by : Map[@plan.Kind, Array[String]] = Map([])
  for derived in program.derived {
    let by = program.goes_by(derived)
    let out = []
    for touches in all {
      for kind in touches.moves(by) {
        if !out.contains(kind.entity()) {
          out.push(kind.entity())
        }
      }
    }
    moved_by[Cell(derived.entity, derived.column)] = out
  }
  let stand : Map[String, (String, @plan.Kind)] = Map([])
  for entity in program.entities {
    if entity.projects is Some(many) {
      stand[entity.name] = (many.source, Cell(many.entity, many.column))
    }
  }
  { moved_by, stand, }
}

///|
/// Whose pens have a say in who is first there: that of the entity it is of. A computed column is moved by whoever makes
/// a row that counts for it or changes one, and those of such rows have a say as well, however far down they are.
///
/// Rows that stand for others have no pen, for nobody writes them: they are there as long as there are any of the others,
/// so whoever moves how many there are says it in the place of theirs.
pub fn Owners::whose(self : Owners, kind : @plan.Kind) -> Array[String] {
  let all = [kind.entity(), ..self.moved_by.get(kind).unwrap_or([])]
  let out = []
  for i = 0; i < all.length(); i = i + 1 {
    if self.stand.get(all[i]) is Some((source, many)) {
      for entity in [source, ..self.moved_by.get(many).unwrap_or([])] {
        if !all.contains(entity) {
          all.push(entity)
        }
      }
    } else if !out.contains(all[i]) {
      out.push(all[i])
    }
  }
  out
}

///|
/// Whether it is for this pen to say who is first there.
pub fn Owners::has_a_say(
  self : Owners,
  pen : String,
  kind : @plan.Kind,
) -> Bool {
  self.whose(kind).contains(pen)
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
  kinds : Array[@plan.Kind]
  /// The pens that have given both a turn, as they are written.
  pens : Array[String]
  /// Those of them that have a say in any of these.
  count : Array[String]
  /// Which of these none of those that count has a say in, though the two do not only read there what the other changes: of
  /// that it is not said who is first.
  left_out : Array[@plan.Kind]
}

///|
/// `kinds`: what they have to do with each other. `clash`: whether they do not only read there what the other changes.
pub fn Owners::says_of(
  self : Owners,
  a : @plan.StepPlan,
  b : @plan.StepPlan,
  kinds : Array[@plan.Kind],
  clash : (@plan.Kind) -> Bool,
) -> Between {
  let pens = a.turns.map(t => t.pen).filter(pen => b.turn_of(pen) is Some(_))
  let count = pens.filter(pen => kinds.iter().any(k => self.has_a_say(pen, k)))
  let left_out = kinds.filter(kind => {
    clash(kind) && !count.iter().any(pen => self.has_a_say(pen, kind))
  })
  { kinds, pens, count, left_out, }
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
/// Where the turns of one rule stand in its layer.
#derive(Debug)
pub(all) struct Seat {
  place : Int32
  /// Those of one place that go by what can be compared have the same.
  strand : Int32
  by : Array[@plan.InOrder[@plan.Ast]]
}

///|
/// Who is first in one layer, as far as it is said by those that have a say.
pub struct Seats {
  priv seats : Map[String, Seat]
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
  /// It is said of this one that it goes by what was there before, and it stands in an order with itself, in which each
  /// finds what the one before it has done.
  AsItWas(String)
}

///|
pub fn Seats::none() -> Seats {
  { seats: Map([]), }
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
  before.place <= seat.place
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
/// to the same; else it is asked which of them is first, and no such application is opened.
///
/// `as_it_was`: whether the first goes by what was there before the second has changed it. Where both stand in the order for
/// what they have to do with others, it comes before that one.
pub fn Seats::of(
  rules : Array[@plan.StepPlan],
  between : (Int32, Int32) -> Between?,
  as_it_was~ : (Int32, Int32) -> Bool,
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
  let by : Array[(Array[@plan.InOrder[@plan.Ast]], String)?] = Array::make(
    n,
    None,
  )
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
  for i in 0..<n {
    for j in i..<n {
      guard between(i, j) is Some(b) && !(b.kinds is []) else { continue }
      guard b.turns(rules[i], rules[j]) is Some((x, y)) else { continue }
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
      } else if level(x, y) is None {
        goes_by(i, x, b.count[0])
        goes_by(j, y, b.count[0])
        class[root(j)] = root(i)
      }
    }
  }
  for i in 0..<n {
    for j in 0..<n {
      if seated[i] && seated[j] && as_it_was(i, j) {
        if i == j {
          wrong.push(AsItWas(rules[i].name))
        } else {
          befores.push((i, j))
        }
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
  for i, rule in rules {
    guard seated[i] else { continue }
    out.seats[rule.name] = {
      place: number[root(i)],
      strand: root(i),
      by: by[i].map_or([], one => one.0),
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
