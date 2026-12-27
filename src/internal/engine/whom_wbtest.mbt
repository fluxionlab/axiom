// Whom a turn finds is told by a few numbers where that can be. Here it is held against what is said of every two.

///|
test "whom a turn finds is told the same as from every two" {
  let mut now = 5UL
  let below = (n : Int32) => {
    now = now * 6364136223846793005UL + 1442695040888963407UL
    ((now >> 33) % n.to_uint64()).to_int()
  }
  let mut even = 0
  let mut listed = 0
  for trial in 0..<20000 {
    let n = 1 + below(9)
    let kinds = 1 + below(3)
    let turns : Array[@order.Said?] = Array::makei(n, _ => {
      guard below(4) > 0 else { return None }
      Some({
        place: below(kinds),
        strand: below(4) / 3,
        by: [(Int(below(3).to_int64()), true)],
        cause: if below(9) == 0 {
          None
        } else {
          Some({ entity: "Book", id: "\{below(8)}", })
        },
      })
    })
    let places = @order.Places::of(turns)
    let lots = []
    for _ in 0..<below(4) {
      let some = Array::makei(n, i => i).filter(_ => below(3) > 0)
      if some is [_, _, ..] {
        lots.push(some)
      }
    }
    let whom = Whom::of(places, lots)
    let line = places.line()
    let beside = (i : Int32, k : Int32) => {
      places.unsaid(i, k) &&
      lots.iter().any(lot => lot.contains(i) && lot.contains(k))
    }
    let all = (i : Int32) => {
      line[:line.search(i).unwrap()]
      .iter()
      .filter(k => places.finds(i, k) || beside(i, k))
      .collect()
    }
    for i in 0..<n {
      let at = "\{trial}, turn \{i}"
      let need = all(i)
      let who = whom.all(i)
      assert_eq(whom.list(i, who), need, msg="\{at}: all")
      assert_eq(whom.so_many(i, who), need.length(), msg="\{at}: how many")
      assert_eq(
        whom.list(i, whom.said(i)),
        need.filter(k => places.finds(i, k)),
        msg="\{at}: said",
      )
      assert_eq(
        whom.finds_unsaid(i),
        need.iter().any(k => !places.finds(i, k)),
        msg="\{at}: others",
      )
      let near = whom.all_beside(i).filter(k => k != i)
      near.sort()
      assert_eq(
        near,
        Array::makei(n, k => k).filter(k => beside(i, k)),
        msg="\{at}: beside",
      )
      let there = Array::makei(n, _ => below(2) > 0)
      assert_eq(
        whom.list(i, whom.among(i, there)),
        need.filter(k => there[k] || places.finds(i, k)),
        msg="\{at}: among some",
      )
      if !whom.even[i] {
        listed += 1
        continue
      }
      even += 1
      // Whoever it finds has found nobody that it does not find.
      for who in [need, need.filter(k => places.finds(i, k))] {
        for k in who {
          assert_true(
            all(k)
            .iter()
            .all(other => who.contains(other) || places.finds(k, other)),
            msg="\{at}: \{k} has found more",
          )
        }
      }
      // And the others of its lot have the same before them.
      for k in near {
        assert_eq(
          whom.list(k, First(0)),
          whom.list(i, First(0)),
          msg="\{at}: beside \{k}",
        )
      }
    }
  }
  assert_true(even > 20000 && listed > 10000)
}

///|
test "who waits for one that is not done is told the same as from every two" {
  let mut now = 9UL
  let below = (n : Int32) => {
    now = now * 6364136223846793005UL + 1442695040888963407UL
    ((now >> 33) % n.to_uint64()).to_int()
  }
  let mut waiting = 0
  for trial in 0..<20000 {
    let n = 2 + below(8)
    let places = @order.Places::of(
      Array::makei(n, _ => {
        guard below(3) > 0 else { return None }
        Some({
          place: below(2),
          strand: 0,
          by: [],
          cause: Some({ entity: "Book", id: "\{below(8)}", }),
        })
      }),
    )
    let some = Array::makei(n, i => i).filter(_ => below(2) > 0)
    let whom = Whom::of(places, if some is [_, _, ..] { [some] } else { [] })
    let halted = Halted::new(whom)
    let gone : Array[Int32] = []
    for i in whom.line {
      let at = "\{trial}, turn \{i}"
      let need = whom.list(i, whom.all(i))
      let left = need.filter(k => !gone.contains(k))
      match halted.left(i) {
        None => assert_eq(left, need, msg=at)
        Some(who) => {
          assert_true(left.length() < need.length(), msg=at)
          waiting += 1
          halted.put(i)
          gone.push(i)
          let waits = need
            .iter()
            .any(k => gone.contains(k) && places.finds(i, k))
          assert_eq(halted.waited_for(i), waits, msg=at)
          if !waits {
            assert_eq(whom.list(i, who), left, msg=at)
          }
          continue
        }
      }
      if below(5) == 0 {
        halted.put(i)
        gone.push(i)
      }
    }
  }
  assert_true(waiting > 5000)
}
