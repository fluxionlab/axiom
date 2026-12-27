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
        [{ of: value(), rising: true, }]
      } else {
        [{ of: value(), rising: false, }, { of: value(), rising: true, }]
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
  guard a.strand == b.strand && a.cause is Some(x) && b.cause is Some(y) else {
    return None
  }
  for n, one in a.by {
    let c = match (one.of, b.by[n].of) {
      (Null, Null) => 0
      (Null, _) => -1
      (_, Null) => 1
      (Int(p), Int(q)) => p.compare(q)
      _ => abort("only these are made here")
    }
    if c != 0 {
      return Some(if one.rising { c } else { -c })
    }
  }
  // One row has caused both, and nothing tells them apart.
  guard x != y else { return None }
  Some(
    if x.entity == y.entity {
      x.id.compare(y.id)
    } else {
      x.entity.compare(y.entity)
    },
  )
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
    let nth_of = (line : Array[Int32]) => {
      let nth = Array::make(n, -1)
      for at, i in line {
        nth[i] = at
      }
      assert_true(
        nth.iter().all(at => at >= 0),
        msg="\{trial}: all are in line",
      )
      nth
    }
    let forth = nth_of(places.line())
    let back = nth_of(places.line(back=true))
    for i in 0..<n {
      for k in 0..<n {
        guard i != k else { continue }
        let first = first_of(turns[k], turns[i])
        assert_eq(
          places.finds(i, k),
          first is Some(c) && c < 0,
          msg="\{trial}: \{i} finds \{k}",
        )
        match first {
          Some(c) => {
            assert_eq(forth[k] < forth[i], c < 0, msg="\{trial}: in line")
            assert_eq(back[k] < back[i], c < 0, msg="\{trial}: and back")
            said += 1
          }
          // Of these the one is first in the one line, and the other in the other.
          None => {
            assert_eq(
              forth[k] < forth[i],
              back[i] < back[k],
              msg="\{trial}: nothing said of \{i} and \{k}",
            )
            unsaid += 1
          }
        }
      }
    }
  }
  assert_true(said > 10000 && unsaid > 10000)
}
