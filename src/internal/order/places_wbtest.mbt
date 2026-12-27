// Who comes first is kept as a few numbers for each turn. Here it is held against what is said of every two.

///|
/// The next of numbers that look as if they came by chance, and are the same each time.
priv struct Chance {
  mut now : UInt64
}

///|
fn Chance::below(self : Chance, n : Int32) -> Int32 {
  self.now = self.now * 6364136223846793005UL + 1442695040888963407UL
  ((self.now >> 33) % n.to_uint64()).to_int()
}

///|
/// Turns of up to three places, with two strands in each and few rows that cause them, so that much falls together.
fn Chance::turns(self : Chance, n : Int32) -> Array[Said?] {
  let value = () => {
    let of : Array[@plan.Value] = [Null, Int(1L), Int(2L), Int(3L)]
    of[self.below(4)]
  }
  Array::makei(n, _ => {
    guard self.below(4) > 0 else { return None }
    let strand = self.below(5) / 3
    Some({
      place: self.below(3) * 10,
      strand,
      by: if strand == 0 {
        [(value(), true)]
      } else {
        [(value(), false), (value(), true)]
      },
      cause: match self.below(6) {
        0 => None
        1 => Some({ entity: "Shelf", id: "1", })
        k => Some({ entity: "Book", id: "\{k}", })
      },
    })
  })
}

///|
/// Below nought where the first comes first, None where nothing says so: told of the two, and not from the numbers.
fn first_of(a : Said?, b : Said?) -> Int32? {
  guard a is Some(a) && b is Some(b) else { return None }
  if a.place != b.place {
    return Some(a.place.compare(b.place))
  }
  guard a.strand == b.strand &&
    a.cause is Some(x) &&
    b.cause is Some(y) &&
    x != y else {
    return None
  }
  for n, one in a.by {
    let c = match (one.0, b.by[n].0) {
      (Null, Null) => 0
      (Null, _) => -1
      (_, Null) => 1
      (Int(p), Int(q)) => p.compare(q)
      _ => abort("only these are made here")
    }
    if c != 0 {
      return Some(if one.1 { c } else { -c })
    }
  }
  Some(
    if x.entity == y.entity {
      x.id.compare(y.id)
    } else {
      x.entity.compare(y.entity)
    },
  )
}

///|
/// Always the first of all that wait for nobody any more.
fn lined_up(turns : Array[Said?]) -> Array[Int32] {
  let out : Array[Int32] = []
  let all = Array::makei(turns.length(), i => i)
  while out.length() < turns.length() {
    for i in all {
      let waits = all
        .iter()
        .any(k => {
          !out.contains(k) && first_of(turns[k], turns[i]) is Some(c) && c < 0
        })
      if !out.contains(i) && !waits {
        out.push(i)
        break
      }
    }
  }
  out
}

///|
test "the numbers tell of any two turns what is said of them" {
  let chance : Chance = { now: 7UL, }
  let mut said = 0
  let mut unsaid = 0
  for trial in 0..<4000 {
    let n = 1 + chance.below(9)
    let turns = chance.turns(n)
    let places = Places::of(turns)
    for i in 0..<n {
      for k in 0..<n {
        guard i != k else { continue }
        let first = first_of(turns[k], turns[i])
        assert_eq(
          places.finds(i, k),
          first is Some(c) && c < 0,
          msg="\{trial}: \{i} finds \{k}",
        )
        assert_eq(
          places.unsaid(i, k),
          first is None,
          msg="\{trial}: nothing said of \{i} and \{k}",
        )
        if first is None {
          unsaid += 1
        } else {
          said += 1
        }
      }
    }
    assert_eq(places.line(), lined_up(turns), msg="\{trial}: the line")
    let some = Array::makei(n, i => i).filter(_ => chance.below(3) > 0)
    assert_eq(
      places.with_another(some),
      some.filter(i => {
        some.iter().any(k => i != k && first_of(turns[i], turns[k]) is None)
      }),
      msg="\{trial}: with another",
    )
  }
  assert_true(said > 10000 && unsaid > 10000)
}

///|
/// Turns that stand to each other by numbers, and whether it is told that they do.
priv struct Turned {
  numbers : Numbers
  told : Bool
}

///|
impl Standing for Turned with fn finds(self, i, k) {
  self.numbers.places.finds(i, k)
}

///|
impl Standing for Turned with fn comes_after(self, i, k) {
  self.numbers.places.finds(k, i)
}

///|
impl Standing for Turned with fn both(_, i, k) {
  i != k
}

///|
impl Standing for Turned with fn twins(self, i, k) {
  let lots = self.numbers.lots
  if i == k {
    lots[i] is [_, ..]
  } else {
    lots[i].iter().any(lot => lots[k].contains(lot)) &&
    self.numbers.places.unsaid(i, k)
  }
}

///|
impl Standing for Turned with fn numbers(self) {
  if self.told {
    Some(self.numbers)
  } else {
    None
  }
}

///|
/// The states in whichever order.
fn Loose::sorted(self : Loose) -> Loose {
  match self {
    To(all) => {
      let all = all.copy()
      all.sort()
      To(all)
    }
    other => other
  }
}

///|
test "sorted by the numbers, a layer tells the same as when every two are asked" {
  let chance : Chance = { now: 11UL, }
  let facts = Facts::new(@plan.Program::empty())
  let columns = ["st", "n"]
  let mut found = 0
  for trial in 0..<3000 {
    let n = 1 + chance.below(8)
    let places = Places::of(chance.turns(n))
    let lots : Array[Array[Int32]] = Array::makei(n, _ => [])
    for lot in 0..<chance.below(3) {
      for
        i in places.with_another(
          Array::makei(n, i => i).filter(_ => chance.below(2) > 0),
        ) {
        lots[i].push(lot)
      }
    }
    let by_numbers : Turned = { numbers: { places, lots, }, told: true, }
    let by_two = { ..by_numbers, told: false, }
    // Half of it is there from the round before, and half is told in this one.
    let mut one = Layer::new(facts)
    let mut other = Layer::new(facts)
    for round in 0..<2 {
      one = one.copy(standing=by_numbers)
      other = other.copy(standing=by_two)
      for i in 0..<n {
        guard chance.below(3) > 0 else { continue }
        let may = May::new()
        let row : @plan.RowKey = { entity: "Book", id: "1", }
        let by = (act : Act) => { act, row: Some(row), arm: [], }
        match chance.below(6) {
          0 => may.does_(Cell(row, "n"), by(Sets))
          1 => may.does_(There(row), by(Goes))
          2 => may.does_(Cell(row, "st"), by(Goes))
          k => may.does_(Cell(row, "st"), by(Moves("st", "to \{k}")))
        }
        one.add(i, may)
        other.add(i, may)
      }
      assert_eq(one.size(), other.size())
      for i in 0..<n {
        let a = one.around(i)
        let b = other.around(i)
        let at = "\{trial}, round \{round}, turn \{i}"
        assert_eq(a.goes(by_numbers), b.goes(by_two), msg="\{at}: goes")
        for column in columns {
          let x = a.loose(by_numbers, "Book", column).sorted()
          let y = b.loose(by_two, "Book", column).sorted()
          assert_true(x == y, msg="\{at}: what may stand in \{column}")
          if !(x is Kept) {
            found += 1
          }
          assert_eq(
            a.shifting(by_numbers, "Book", column),
            b.shifting(by_two, "Book", column),
            msg="\{at}: whether \{column} is written",
          )
          for maker in 0..<n {
            assert_eq(
              a.later(by_numbers, maker, "Book", column),
              b.later(by_two, maker, "Book", column),
              msg="\{at}: who writes \{column} of a row of \{maker}",
            )
          }
        }
      }
    }
  }
  assert_true(found > 5000)
}
