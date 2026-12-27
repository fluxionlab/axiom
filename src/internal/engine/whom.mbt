// Whom each turn of a layer finds: those that are said to come before it, and of those of which it does not matter who is
// first the ones that have had their turn. There may be thousands of turns, each finding all that were before it, and so
// this is not written down for each. Nearly always it is told by a few numbers, and whoever is found has found nobody
// that the other does not find as well. Such a turn is **even** here. What another finds is listed one by one.

///|
/// Who is found, as they are lined up.
priv enum Who {
  /// Of an even one: all that are said to come before it, and so many of its lot.
  First(Int32)
  These(Array[Int32])
}

///|
priv struct Whom {
  places : @order.Places
  /// See `Places::line`, and where each stands in it.
  line : Array[Int32]
  nth : Array[Int32]
  /// The lots it is in, as the table has them.
  lots : Array[Array[Int32]]
  in_lots : Array[Array[Int32]]
  even : Array[Bool]
  /// Of an even one: the lot of those that it does not matter of which is first, all of them said to come after the same;
  /// and which it is of these. -1 where there is no other like it.
  lot : Array[Int32]
  at : Array[Int32]
  alike : Array[Array[Int32]]
  /// By the place and by the strand, as they are lined up.
  of_place : Array[Array[Int32]]
  of_strand : Array[Array[Int32]]
  /// How many of its strand are before it.
  before : Array[Int32]
  /// Whom one that is not even finds, once it has been asked.
  listed : Map[Int32, Array[Int32]]
}

///|
/// `lots`: see `Table::lots`.
fn Whom::of(places : @order.Places, lots : Array[Array[Int32]]) -> Whom {
  let line = places.line()
  let n = line.length()
  let whom : Whom = {
    places,
    line,
    nth: Array::make(n, 0),
    lots,
    in_lots: Array::makei(n, _ => []),
    even: Array::make(n, true),
    lot: Array::make(n, -1),
    at: Array::make(n, 0),
    alike: [],
    of_place: [],
    of_strand: [],
    before: Array::make(n, 0),
    listed: Map([]),
  }
  let put = (all : Array[Array[Int32]], at : Int32, i : Int32) => {
    while all.length() <= at {
      all.push([])
    }
    all[at].push(i)
  }
  for nth, i in line {
    whom.nth[i] = nth
    if places.place[i] >= 0 {
      put(whom.of_place, places.place[i], i)
      put(whom.of_strand, places.strand[i], i)
    }
  }
  for lot, all in lots {
    for i in all {
      whom.in_lots[i].push(lot)
    }
  }
  whom.look_who_is_even()
  whom
}

///|
fn Whom::look_who_is_even(self : Whom) -> Unit {
  let places = self.places
  let n = self.line.length()
  if !places.even() {
    self.even.fill(false)
    return
  }
  // One row may have caused two of a strand with another between them, that finds the one and is found by the other. So
  // these find some of those before them and not the others.
  let crossed = self.of_strand.map(all => {
    let at_of : Map[Int32, Int32] = Map([])
    all
    .iter()
    .any(i => {
      at_of.get_or_init(places.cause[i], () => places.at[i]) != places.at[i]
    })
  })
  for all in self.of_strand {
    for nth, i in all {
      self.before[i] = if nth > 0 && places.at[all[nth - 1]] == places.at[i] {
        self.before[all[nth - 1]]
      } else {
        nth
      }
    }
  }
  // Those that find one of which nothing is said, and not whom that one finds.
  let mixed = Array::make(n, false)
  let mix = (all : Array[Int32]) => {
    for i in all {
      mixed[i] = true
    }
  }
  let lots : Array[Array[Int32]] = []
  for all in self.lots {
    // Of those that come after the very same nothing is said; and it has to be said of all others.
    let level : Map[(Int32, Int32), Array[Int32]] = Map([])
    for i in all {
      level.get_or_init((places.strand[i], places.at[i]), () => []).push(i)
    }
    let first = level.values().map(those => those[0]).collect()
    let strand_at : Map[Int32, Int32] = Map([])
    let cause_at : Map[(Int32, Int32), Int32] = Map([])
    if first.length() == 1 ||
      first
      .iter()
      .all(i => {
        places.place[i] >= 0 &&
        strand_at.get_or_init(places.place[i], () => places.strand[i]) ==
        places.strand[i] &&
        cause_at.get_or_init((places.strand[i], places.cause[i]), () => i) == i
      }) {
      for _, those in level {
        if those is [_, _, ..] {
          lots.push(those)
        }
      }
    } else {
      mix(all)
    }
  }
  // The greatest first: one that is in several has to find no others than those of the greatest.
  lots.sort_by((x, y) => y.length().compare(x.length()))
  for all in lots {
    let lot = self.lot[all[0]]
    if all.iter().any(i => self.lot[i] != lot) {
      mix(all)
    } else if lot < 0 {
      for at, i in all {
        self.lot[i] = self.alike.length()
        self.at[i] = at
      }
      self.alike.push(all)
    }
  }
  for all in self.alike {
    if all.iter().any(i => mixed[i]) {
      mix(all)
    }
  }
  // Whoever comes after one of these finds it as well, and not whom it has found.
  let mut least = self.of_place.length()
  for i, yes in mixed {
    if yes && places.place[i] >= 0 && places.place[i] < least {
      least = places.place[i]
    }
  }
  for i in 0..<n {
    self.even[i] = !mixed[i] &&
      (
        places.place[i] < 0 ||
        (places.place[i] < least && !crossed[places.strand[i]])
      )
  }
}

///|
/// Whether it does not matter which of the two is first, as long as the second finds what the first has done.
fn Whom::beside(self : Whom, i : Int32, k : Int32) -> Bool {
  self.in_lots[i].iter().any(lot => self.in_lots[k].contains(lot)) &&
  self.places.unsaid(i, k)
}

///|
/// All of these, whichever has its turn first. It may be one of them itself.
fn Whom::all_beside(self : Whom, i : Int32) -> Array[Int32] {
  if self.even[i] {
    return if self.lot[i] < 0 { [] } else { self.alike[self.lot[i]] }
  }
  let out = []
  for lot in self.in_lots[i] {
    for k in self.lots[lot] {
      if self.places.unsaid(i, k) && !out.contains(k) {
        out.push(k)
      }
    }
  }
  out
}

///|
/// Whom it finds where all are there.
fn Whom::all(self : Whom, i : Int32) -> Who {
  if self.even[i] {
    return First(self.at[i])
  }
  These(
    self.listed.get_or_init(i, () => {
      self.line[:self.nth[i]]
      .iter()
      .filter(k => self.places.finds(i, k) || self.beside(i, k))
      .collect()
    }),
  )
}

///|
/// Only those that are said to come before it.
fn Whom::said(self : Whom, i : Int32) -> Who {
  match self.all(i) {
    First(_) => First(0)
    These(all) => These(all.filter(k => self.places.finds(i, k)))
  }
}

///|
/// Whether there are any others among them.
fn Whom::finds_unsaid(self : Whom, i : Int32) -> Bool {
  match self.all(i) {
    First(so_many) => so_many > 0
    These(all) => all.iter().any(k => !self.places.finds(i, k))
  }
}

///|
/// Whom it finds where only these are there. Those that are said to be before it are there for it, whoever looks.
fn Whom::among(self : Whom, i : Int32, there : Array[Bool]) -> Who {
  match self.all(i) {
    First(0) => First(0)
    First(so_many) => {
      let lot = self.alike[self.lot[i]]
      let mut nth = 0
      while nth < so_many && there[lot[nth]] {
        nth += 1
      }
      if lot[nth:so_many].iter().any(k => there[k]) {
        These(
          self
          .list(i, First(so_many))
          .filter(k => there[k] || self.places.finds(i, k)),
        )
      } else {
        First(nth)
      }
    }
    These(all) => These(all.filter(k => there[k] || self.places.finds(i, k)))
  }
}

///|
/// All of them, as they are lined up.
fn Whom::list(self : Whom, i : Int32, who : Who) -> Array[Int32] {
  match who {
    These(all) => all
    First(so_many) =>
      self.line[:self.nth[i]]
      .iter()
      .filter(k => {
        self.places.finds(i, k) ||
        (self.lot[i] >= 0 && self.lot[k] == self.lot[i] && self.at[k] < so_many)
      })
      .collect()
  }
}

///|
fn Whom::so_many(self : Whom, i : Int32, who : Who) -> Int32 {
  match who {
    These(all) => all.length()
    First(so_many) => {
      let mut out = so_many
      if self.places.place[i] >= 0 {
        for place in 0..<self.places.place[i] {
          out += self.of_place[place].length()
        }
        out += self.before[i]
      }
      out
    }
  }
}

///|
/// Those that are not done, for one that they find has refused, or they have themselves.
priv struct Halted {
  whom : Whom
  all : Array[Bool]
  mut any : Bool
  /// The first of each lot that is, and the first place and the first of each strand.
  lots : Map[Int32, Int32]
  mut place : Int32
  strands : Map[Int32, Int32]
}

///|
fn Halted::new(whom : Whom) -> Halted {
  {
    whom,
    all: Array::make(whom.line.length(), false),
    any: false,
    lots: Map([]),
    place: whom.of_place.length(),
    strands: Map([]),
  }
}

///|
fn Halted::put(self : Halted, i : Int32) -> Unit {
  let { places, lot, at, .. } = self.whom
  self.any = true
  self.all[i] = true
  let least = (all : Map[Int32, Int32], by : Int32, at : Int32) => {
    if !(all.get(by) is Some(was) && was <= at) {
      all[by] = at
    }
  }
  if lot[i] >= 0 {
    least(self.lots, lot[i], at[i])
  }
  if places.place[i] >= 0 {
    if places.place[i] < self.place {
      self.place = places.place[i]
    }
    least(self.strands, places.strand[i], places.at[i])
  }
}

///|
/// Whether one is not done that is said to come before this one.
fn Halted::waited_for(self : Halted, i : Int32) -> Bool {
  guard self.any else { return false }
  let { places, even, line, nth, .. } = self.whom
  if !even[i] {
    return line[:nth[i]].iter().any(k => self.all[k] && places.finds(i, k))
  }
  self.place < places.place[i] ||
  (self.strands.get(places.strand[i]) is Some(at) && at < places.at[i])
}

///|
/// Whom it finds of those that are done, where not all are.
fn Halted::left(self : Halted, i : Int32) -> Who? {
  guard self.any else { return None }
  match self.whom.all(i) {
    First(so_many) =>
      match self.lots.get(self.whom.lot[i]) {
        Some(done) if done < so_many => Some(First(done))
        _ => if self.waited_for(i) { Some(First(so_many)) } else { None }
      }
    These(all) => {
      let left = all.filter(k => !self.all[k])
      if left.length() < all.length() {
        Some(These(left))
      } else {
        None
      }
    }
  }
}
