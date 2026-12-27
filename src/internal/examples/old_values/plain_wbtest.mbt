// What has to be said of these rules, told from what is written of them and from nothing else: which columns each
// reads and which it writes, and whether it is said who is first. No number is looked at, and no condition is
// taken for one that cannot hold.

///|
priv struct Plain {
  /// Two of one layer write one column, or one of them does it twice, and nothing says who is first. The layer.
  meets : Array[Int32]
  /// The layer, the rule and the column it reads while another of that layer writes it.
  old : Array[(Int32, Int32, Int32)]
  /// The layer, the rule and the column it puts something back into that has been read from there.
  carried : Array[(Int32, Int32, Int32)]
  /// The same, wherever the value comes from, if it is not a number that is written there.
  outright : Array[(Int32, Int32, Int32)]
}

///|
fn Val::reads(self : Val) -> Array[Int32] {
  match self {
    Col(c) | Less(c, _) | Twice(c) => [c]
    K(_) | Given => []
  }
}

///|
/// The column it writes, and what it is told by. What is added to a column is not read from there.
fn Put::told_by(self : Put) -> (Int32, Val) {
  match self {
    Sets(c, Less(d, k)) if c == d => (c, K(-k))
    Sets(c, v) | Adds(c, v) => (c, v)
  }
}

///|
fn R::reads(self : R) -> Array[Int32] {
  let out = []
  match self.if_ {
    Always => ()
    Above(x, y) | NotAbove(x, y) =>
      for one in [x, y] {
        if one is C(c) {
          out.push(c)
        }
      }
  }
  for put in self.puts() {
    out.append(put.told_by().1.reads())
  }
  if self.slip is Some(v) {
    out.append(v.reads())
  }
  out
}

///|
fn R::writes(self : R) -> Array[Int32] {
  let out = self.puts().map(put => put.told_by().0)
  if self.slip is Some(_) {
    out.push(2)
  }
  out
}

///|
fn Set::parts(self : Set) -> Array[Array[R]] {
  [self.start, self.first, self.then]
}

///|
/// Whether one rule may be done more than once in a layer.
fn Set::again(self : Set, part : Int32) -> Bool {
  part != 0 &&
  !(self.one &&
  (part == 1 || self.first.filter(r => r.slip is Some(_)).length() <= 1))
}

///|
fn Set::plain(self : Set) -> Plain {
  let out : Plain = { meets: [], old: [], carried: [], outright: [], }
  // Of which columns there may be something in each: the three, and what the rule has been given.
  let mut holds : Array[Array[Int32]] = [[], [], []]
  let add = (to : Array[Int32], c : Int32) => if !to.contains(c) { to.push(c) }
  let mut given : Array[Int32] = []
  for part, rules in self.parts() {
    // Where no slip is made, nothing comes of one.
    if part == 2 && !self.first.iter().any(r => r.slip is Some(_)) {
      break
    }
    if part == 1 && self.reads {
      given = [0]
    }
    for i, r in rules {
      for j, other in rules {
        guard i != j || self.again(part) else { continue }
        // One place for two rules says nothing of the two where one thing causes both.
        if r.place is Some(p) && other.place is Some(q) && (i == j || p != q) {
          continue
        }
        for c in other.writes() {
          // Two that make rows do not meet in what counts these, unless one of them reads it.
          let apart = c == 2 &&
            !r.reads().contains(c) &&
            !other.reads().contains(c)
          if !apart && r.writes().contains(c) && !out.meets.contains(part) {
            out.meets.push(part)
          }
          if r.reads().contains(c) && !out.old.contains((part, i, c)) {
            out.old.push((part, i, c))
          }
        }
      }
    }
    let of = (holds : Array[Array[Int32]], v : Val) => {
      let of = []
      for c in v.reads() {
        add(of, c)
        for more in holds[c] {
          add(of, more)
        }
      }
      if v is Given {
        for more in given {
          add(of, more)
        }
      }
      of
    }
    // What is written here may be read here as well, by one that comes later; but not by the one that writes it, where
    // that is done once.
    let before = holds
    let after = (without : Int32?) => {
      let holds = before.map(all => all.copy())
      for _ in 0..<3 {
        for i, r in rules {
          guard without != Some(i) else { continue }
          for put in r.puts() {
            let (c, v) = put.told_by()
            for one in of(holds, v) {
              add(holds[c], one)
            }
          }
        }
      }
      holds
    }
    for i, r in rules {
      let holds = after(if self.again(part) { None } else { Some(i) })
      for put in r.puts() {
        guard put is Sets(_, _) else { continue }
        let (c, v) = put.told_by()
        // Read where it is put, nothing can have come between.
        let back = (v is Given && given.contains(c)) ||
          v.reads().iter().any(d => d != c && holds[d].contains(c))
        if back && self.others_write(part, i, c) {
          out.carried.push((part, i, c))
        }
        if !(v is K(_)) && v.reads() != [c] && self.others_write(part, i, c) {
          out.outright.push((part, i, c))
        }
      }
    }
    holds = after(None)
    if part == 1 {
      let next = []
      for r in rules {
        if r.slip is Some(v) {
          for one in of(holds, v) {
            add(next, one)
          }
        }
      }
      given = next
    }
  }
  out
}

///|
/// Whether two meet of which it is neither said who is first nor that the one goes by what was there.
fn Set::says_too_little(self : Set) -> Bool {
  let plain = self.plain()
  !(plain.meets is []) ||
  plain.old
  .iter()
  .any(one => !self.parts()[one.0][one.1].as_read.contains(one.2))
}

///|
/// Whether anything else writes this column, in this layer or before: another rule, or this one for something else.
fn Set::others_write(self : Set, part : Int32, rule : Int32, c : Int32) -> Bool {
  for p, rules in self.parts() {
    if p > part {
      break
    }
    for i, r in rules {
      if r.writes().contains(c) && (p != part || i != rule || self.again(part)) {
        return true
      }
    }
  }
  false
}

///|
/// Whether what is to be said of this layer would contradict itself: whoever goes by what was there before comes before
/// all that change it, and by their places or by the same some of these come before him. So it is as well where he
/// changes it himself, more than once and in an order; and where he stands in one place with another that changes it,
/// and several rows cause them: of the second row he comes after that one of the first.
fn Set::both_ways(self : Set, part : Int32) -> Bool {
  let rules = self.parts()[part]
  let old = self.plain().old.filter(one => one.0 == part)
  let n = rules.length()
  let before = Array::makei(n, i => {
    Array::makei(n, j => {
      let (a, b) = (rules[i], rules[j])
      (a.place is Some(p) && b.place is Some(q) && p < q) ||
      old.iter().any(one => one.1 == i && i != j && b.writes().contains(one.2))
    })
  })
  for k in 0..<n {
    for i in 0..<n {
      for j in 0..<n {
        before[i][j] = before[i][j] || (before[i][k] && before[k][j])
      }
    }
  }
  Array::makei(n, i => i)
  .iter()
  .any(i => {
    before[i][i] ||
    (
      rules[i].place is Some(_) &&
      self.again(part) &&
      old
      .iter()
      .any(one => {
        one.1 == i &&
        rules
        .iter()
        .any(r => r.place == rules[i].place && r.writes().contains(one.2))
      })
    )
  })
}

///|
/// The same rules with all that is asked for said. Where two meet, or what is to be said would contradict the places
/// there are, each rule of that layer is given a place of its own.
fn Set::saying(self : Set, dice : Dice) -> Set {
  let place = (part : Int32, rules : Array[R]) => {
    guard self.plain().meets.contains(part) || self.both_ways(part) else {
      return rules
    }
    let places = Array::makei(rules.length(), i => i)
    rules.map(r => {
      ({ ..r, place: Some(places.remove(dice.roll(places.length()))), } : R)
    })
  }
  let placed = {
    ..self,
    start: place(0, self.start),
    first: place(1, self.first),
    then: place(2, self.then),
  }
  let plain = placed.plain()
  let more = (part : Int32, rules : Array[R]) => {
    let mine = (all : Array[(Int32, Int32, Int32)], i : Int32) => {
      all.filter(one => one.0 == part && one.1 == i).map(one => one.2)
    }
    rules.mapi((i, r) => {
      ..r,
      as_read: mine(plain.old, i),
      over: mine(plain.carried, i),
    })
  }
  {
    ..placed,
    start: more(0, placed.start),
    first: more(1, placed.first),
    then: more(2, placed.then),
  }
}

///|
/// The same, but that it is not said of any value that it is put over what has come in between.
fn Set::saying_nothing_over(self : Set) -> Set {
  let silent = (rules : Array[R]) => rules.map(r => ({ ..r, over: [], } : R))
  {
    ..self,
    start: silent(self.start),
    first: silent(self.first),
    then: silent(self.then),
  }
}
