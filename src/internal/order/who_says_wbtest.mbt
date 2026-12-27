// Where the rules of a layer stand is laid down in a few numbers. Here it is held against what is said of every two.

///|
/// What is said of two rules, told from the turns they were given and from nothing else.
priv enum OfTwo {
  Nothing
  NotSaid
  Before
  After
  /// They stand at one place, and it is told by what each goes by.
  Beside
  Against
}

///|
/// What each may go by: columns of whatever has caused it.
fn by_columns(which : Int32) -> Array[@plan.InOrder[@plan.Ast]] {
  let column = (name : String) => {
    @plan.Ast::Cell(Event, { from: "Order", hops: [], column: name, ty: Int, })
  }
  match which {
    0 => []
    1 => [{ of: column("n"), rising: true, }]
    2 => [{ of: column("n"), rising: false, }]
    3 => [{ of: column("m"), rising: true, }]
    _ =>
      [{ of: column("n"), rising: true, }, { of: column("m"), rising: false, }]
  }
}

///|
fn of_two(a : @plan.StepPlan, b : @plan.StepPlan, between : Between?) -> OfTwo {
  guard between is Some(between) else { return Nothing }
  let all = between.count.map(pen => {
    (a.turn_of(pen).unwrap(), b.turn_of(pen).unwrap())
  })
  guard all is [(x, y), ..] else { return NotSaid }
  let c = x.place.compare(y.place)
  let same = all
    .iter()
    .all(two => {
      let (p, q) = two
      if c == 0 {
        p.place == q.place && p.by == x.by && q.by == y.by
      } else {
        c * p.place.compare(q.place) > 0
      }
    })
  guard same else { return Against }
  if c < 0 {
    Before
  } else if c > 0 {
    After
  } else if level(x, y) is None {
    Beside
  } else {
    NotSaid
  }
}

///|
/// Whether one comes before itself by way of others, where to stand beside another is to come neither before nor after it.
fn goes_round(n : Int32, of : (Int32, Int32) -> OfTwo) -> Bool {
  // By way of nobody it is not known yet; then whether there is a way, and whether anybody on it comes before the next.
  let ways = Array::makei(n * n, at => {
    match of(at / n, at % n) {
      Before => 2
      Beside => 1
      _ => 0
    }
  })
  for k in 0..<n {
    for i in 0..<n {
      for j in 0..<n {
        let (a, b) = (ways[i * n + k], ways[k * n + j])
        let by_way = if a == 0 || b == 0 { 0 } else if a > b { a } else { b }
        if by_way > ways[i * n + j] {
          ways[i * n + j] = by_way
        }
      }
    }
  }
  Array::makei(n, i => ways[i * n + i]).contains(2)
}

///|
test "where the rules of a layer stand tells of every two what is said of them, and where that is no order it is told" {
  let chance : Chance = { now: 23UL, }
  let pens = ["Order", "Shelf", "Book"]
  // How often each of these has come up.
  let so_many : Map[String, Int32] = Map([])
  let count = (what : String) => {
    so_many[what] = so_many.get(what).unwrap_or(0) + 1
  }
  for trial in 0..<20000 {
    let n = 1 + chance.below(5)
    let rules : Array[@plan.StepPlan] = Array::makei(n, i => {
      let turns : Array[@plan.TurnPlan] = []
      for pen in pens {
        if chance.below(3) > 0 {
          turns.push({
            pen,
            line: {
              place: chance.below(3) * 10,
              by: by_columns([0, 0, 0, 1, 1, 2, 3, 4][chance.below(8)]),
            },
          })
        }
      }
      { name: "\{i}", entity: "Shelf", host: At(OwnRow), arms: [], turns, }
    })
    let told : Map[(Int32, Int32), Between] = Map([])
    for i in 0..<n {
      for j in i..<n {
        guard chance.below(3) > 0 else { continue }
        let all = pens.filter(pen => {
          rules[i].turn_of(pen) is Some(_) && rules[j].turn_of(pen) is Some(_)
        })
        // Mostly one has a say, and then not the same one everywhere.
        let one = pens[chance.below(3)]
        told[(i, j)] = {
          kinds: [There("Shelf")],
          pens: all,
          count: if chance.below(4) > 0 {
            all.filter(pen => pen == one)
          } else {
            all
          },
          left_out: [],
        }
      }
    }
    let of = (i : Int32, j : Int32) => {
      if i <= j {
        of_two(rules[i], rules[j], told.get((i, j)))
      } else {
        match of_two(rules[j], rules[i], told.get((j, i))) {
          Before => After
          After => Before
          other => other
        }
      }
    }
    // Now and then one goes by what was there before another has changed it, or before itself.
    let old = Array::makei(n * n, _ => chance.below(12) == 0)
    let as_it_was = (i : Int32, j : Int32) => old[i * n + j]
    let (seats, wrong) = Seats::of(rules, as_it_was~, (i, j) => told.get((i, j)))
    let seated = Array::makei(n, i => {
      Array::makei(n, j => {
        told.get(if i <= j { (i, j) } else { (j, i) })
        is Some({ count: [_, ..], .. })
      }).contains(true)
    })
    let kept = (i : Int32, j : Int32) => {
      seated[i] && seated[j] && as_it_was(i, j)
    }
    // One that stands beside two others goes by the same with both.
    let two_ways = Array::makei(n, i => i).any(i => {
      let by = []
      for j in 0..<n {
        if of(i, j) is Beside {
          let pen = told[if i < j { (i, j) } else { (j, i) }].count[0]
          by.push(rules[i].turn_of(pen).unwrap().by)
        }
      }
      by.iter().any(one => one != by[0])
    })
    let mut against = false
    for i in 0..<n {
      for j in 0..<n {
        if of(i, j) is Against {
          against = true
        }
      }
    }
    let itself = Array::makei(n, i => kept(i, i)).contains(true)
    let round = !against &&
      goes_round(n, (i, j) => if kept(i, j) { Before } else { of(i, j) })
    assert_eq(
      !(wrong is []),
      against || two_ways || round,
      msg="\{trial}: whether it is an order",
    )
    if wrong is [_, ..] {
      count(
        if against {
          "against"
        } else if two_ways {
          "goes by two"
        } else if itself {
          "itself as it was"
        } else {
          "round"
        },
      )
      continue
    }
    for i in 0..<n {
      for j in 0..<n {
        if as_it_was(i, j) {
          count("as it was")
          assert_false(seats.may_find(rules[i].name, rules[j].name))
        }
      }
    }
    // As a dispatch has its turns: each rule for a few rows.
    let value = (row : @plan.RowKey, ast : @plan.Ast) => {
      guard ast is Cell(_, path) else { return @plan.Value::Null }
      let k = row.id.length() + (if path.column == "n" { 1 } else { 0 })
      @plan.Value::Int((k % 2).to_int64())
    }
    let turns : Array[(Int32, @plan.RowKey)] = []
    for i in 0..<n {
      for id in ["a", "bb", "cc", "ddd"] {
        if chance.below(2) == 0 {
          turns.push((i, { entity: "Order", id, }))
        }
      }
    }
    let places = Places::of(
      turns.map(turn => {
        match seats.get(rules[turn.0].name) {
          None => None
          Some(seat) =>
            Some({
              place: seat.place,
              strand: seat.strand,
              by: seat.by.map(by => {
                of: value(turn.1, by.of),
                rising: by.rising,
              }),
              cause: Some(turn.1),
            })
        }
      }),
    )
    for a, x in turns {
      for b, y in turns {
        guard a != b else { continue }
        let first = match of(x.0, y.0) {
          Before => Some(true)
          After => Some(false)
          // One row has caused both: this is told before it is opened as well.
          Beside if x.1 == y.1 => continue
          Beside => {
            let pen = told[if x.0 < y.0 { (x.0, y.0) } else { (y.0, x.0) }].count[0]
            let c = first_of(
              Some({
                place: 0,
                strand: 0,
                by: rules[x.0].turn_of(pen).unwrap().by.map(by => {
                  of: value(x.1, by.of),
                  rising: by.rising,
                }),
                cause: Some(x.1),
              }),
              Some({
                place: 0,
                strand: 0,
                by: rules[y.0].turn_of(pen).unwrap().by.map(by => {
                  of: value(y.1, by.of),
                  rising: by.rising,
                }),
                cause: Some(y.1),
              }),
            )
            c.map(c => c < 0)
          }
          // Whatever the numbers tell of these: either neither has anything to do with the other, or no such application is
          // opened.
          Nothing | NotSaid | Against => continue
        }
        count("said")
        assert_eq(
          (places.finds(b, a), places.finds(a, b)),
          (first == Some(true), first == Some(false)),
          msg="\{trial}: \{x.0} for \{x.1.id} and \{y.0} for \{y.1.id}",
        )
      }
    }
  }
  for
    what in [
      "against", "goes by two", "round", "itself as it was", "as it was", "said",
    ] {
    assert_true(
      so_many.get(what).unwrap_or(0) > 20,
      msg="\{what}: \{so_many.get(what).unwrap_or(0)}",
    )
  }
}
