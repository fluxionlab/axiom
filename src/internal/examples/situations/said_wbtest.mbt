// Rules about the stools of a hall (`stools_wbtest.mbt`) of which it is said, or not, where they
// stand. What has to come of it is written out here and worked out by hand as well.

///|
fn r(how : How, cond : C, n : V?, move_ : Int32, place : Int32?) -> R {
  { how, cond, yes: { n, m: None, move_, }, other: None, place, }
}

///|
/// `expect` has to be what the engine does, and what every order comes to that is not said against;
/// where an order is asked for, there have to be orders that end differently, or else all of them come to `though`.
async fn said(
  name : String,
  ones : Array[R],
  stools : Array[(Int64, Int64, Int64, String)],
  expect : String,
  by~ : Array[Int64] = [1L],
  few~ : Bool = false,
  most~ : Int64 = 0L,
  though? : String,
) -> Unit {
  let hand = all_orders(ones, by, stools, most, few)
  let right = match (expect, though) {
    ("needs an order", None) => hand.length() > 1
    (_, Some(end)) => hand == [end]
    _ => hand == [expect]
  }
  guard right else {
    fail(
      "\{name}: by hand it comes to \{@debug.to_string(hand)}, and not to \{expect}",
    )
  }
  on_both(name, expect, store => {
    engine_does(store, ones, true, by, stools, most, few)
  })
}

///|
/// Rules that come to the same whoever is first. That is not told by the columns, so an order is asked for all the
/// same; and whichever way round it is said, it comes to `expect`.
async fn whoever_is_first(
  name : String,
  ones : Array[R],
  stools : Array[(Int64, Int64, Int64, String)],
  expect : String,
  by~ : Array[Int64] = [1L],
) -> Unit {
  let place = (of : (Int32) -> Int32?) => {
    ones.mapi((i, one) => { ..one, place: of(i), })
  }
  said(
    "\{name}, nothing said",
    place(_ => None),
    stools,
    "needs an order",
    by~,
    though=expect,
  )
  said(name, place(i => Some(i)), stools, expect, by~)
  said("\{name}, turned", place(i => Some(9 - i)), stools, expect, by~)
}

///|
async test "it is said where each stands, whichever is listed first" {
  let two = [(1L, 0L, 0L, "p"), (3L, 1L, 0L, "p")]
  said(
    "dropped, given a number, and then another is given the total",
    [
      r(ByK(1L, true), All, None, 2, Some(0)),
      r(ByK(1L, true), All, Some(Lit(5L)), 0, Some(1)),
      r(ByK(3L, true), All, Some(TheSum), 0, Some(2)),
    ],
    two,
    "1 5 0 d, 3 1 0 p | 100",
  )
  said(
    "the same, listed the other way",
    [
      r(ByK(3L, true), All, Some(TheSum), 0, Some(2)),
      r(ByK(1L, true), All, Some(Lit(5L)), 0, Some(1)),
      r(ByK(1L, true), All, None, 2, Some(0)),
    ],
    two,
    "1 5 0 d, 3 1 0 p | 100",
  )
  said(
    "the same, but the one that is dropped has counted before",
    [
      r(ByK(1L, true), All, None, 2, Some(0)),
      r(ByK(1L, true), All, Some(Lit(5L)), 0, Some(1)),
      r(ByK(3L, true), All, Some(TheSum), 0, Some(2)),
    ],
    [(1L, 2L, 0L, "p"), (3L, 1L, 0L, "p")],
    "1 5 0 d, 3 1 0 p | 100",
  )
  said(
    "all go, then one is there again",
    [
      r(Each(None, false, false, false), All, None, 3, Some(0)),
      r(OrMake(1L), Held(0L), Some(Lit(1L)), 0, Some(1)),
    ],
    two,
    "1 0 0 p | 0",
  )
  said(
    "one is made sure of, nothing is said",
    [
      r(Each(None, false, false, false), All, None, 3, None),
      r(OrMake(1L), Held(0L), Some(Lit(1L)), 0, None),
    ],
    two,
    "needs an order",
  )
  // Two rules only, and all numbers nought: the first moves them out of the total, the second adds to
  // each while the total is below three.
  said(
    "two rules: all dropped, then one more to each while the total is below three",
    [
      r(Each(None, false, false, false), All, None, 2, Some(0)),
      r(Each(None, false, false, false), Sum(3L), Some(Plus(1L)), 0, Some(1)),
    ],
    [(1L, 0L, 0L, "p"), (3L, 0L, 0L, "p"), (5L, 0L, 0L, "p")],
    "1 2 0 d, 3 2 0 d, 5 2 0 d | 300",
    by=[1L, 1L],
  )
  // Taken or made by its key, and given what the cause says: nothing is said of the order.
  said(
    "taken or made, and given what is told, nothing is said",
    [
      {
        how: OrMake(7L),
        cond: MLess(3L),
        yes: { n: None, m: Some(By), move_: 0, },
        other: None,
        place: None,
      },
    ],
    two,
    "needs an order",
    by=[3L, 4L],
  )
  said(
    "taken or made, and given what is told, listed the other way",
    [
      {
        how: OrMake(7L),
        cond: MLess(3L),
        yes: { n: None, m: Some(By), move_: 0, },
        other: None,
        place: None,
      },
    ],
    two,
    "needs an order",
    by=[4L, 3L],
  )
}

///|
/// What the third does comes to count for the second only by what the first does: the stool that it
/// gives a number to is in the total only once it is held.
async test "a third of which nothing is said" {
  let act = (n : V?, move_ : Int32) => ({ n, m: None, move_, } : Act)
  let stools = [(1L, 0L, 0L, "p"), (3L, 1L, 0L, "h")]
  let take : R = {
    how: ByK(1L, false),
    cond: All,
    yes: act(None, 1),
    other: None,
    place: Some(0),
  }
  let few : R = {
    how: ByK(3L, false),
    cond: Sum(4L),
    yes: act(Some(Plus(1L)), 0),
    other: None,
    place: Some(1),
  }
  let five : R = {
    how: ByK(1L, false),
    cond: All,
    yes: act(Some(Lit(5L)), 0),
    other: None,
    place: None,
  }
  said(
    "it is taken, then the total is gone by; nothing is said of the one that gives it five",
    [take, few, five],
    stools,
    "needs an order",
    few=true,
  )
  said(
    "it is given five first, then taken, then the total is gone by",
    [
      { ..five, place: Some(0), },
      { ..take, place: Some(1), },
      { ..few, place: Some(2), },
    ],
    stools,
    "1 5 0 h, 3 1 0 h | 10000",
    few=true,
  )
}

///|
/// What becomes of a stool: its two numbers, and where it goes.
fn act(n : V?, m : V?, move_ : Int32) -> Act {
  { n, m, move_, }
}

///|
/// What two rules do alike moves a total, or takes along another row, and one of them asks for that:
/// so it does tell which of them is first. The checks at random have found these four.
async test "doing the same is no reason to say nothing where one asks what the other moves" {
  let rule = (how : How, cond : C, yes : Act, place : Int32?) => {
    ({ how, cond, yes, other: None, place, } : R)
  }
  let each = Each(None, false, false, false)
  said(
    "two are dropped, and one more where none is held",
    [
      rule(
        Each(Some(2), false, false, false),
        MLess(1L),
        act(None, None, 2),
        Some(1),
      ),
      rule(ByK(3L, false), Held(1L), act(None, None, 2), None),
      rule(ByK(6L, false), All, act(Some(Lit(1L)), Some(K), 1), None),
    ],
    [(1L, 1L, 0L, "h"), (3L, 1L, 1L, "p")],
    "needs an order",
    by=[4L],
  )
  said(
    "each is dropped while little is held, and the first of those with a small number",
    [
      rule(Most_(Plus(1L)), All, act(None, None, 0), None),
      rule(each, Sum(2L), act(None, None, 2), Some(0)),
      rule(
        Each(Some(1), false, false, false),
        MLess(2L),
        act(None, None, 2),
        Some(0),
      ),
    ],
    [(1L, 3L, 0L, "h"), (3L, 2L, 2L, "p"), (5L, 3L, 1L, "p")],
    "needs an order",
    by=[4L],
    few=true,
  )
  said(
    "each is taken while few are held, and each that is free",
    [
      rule(Each(None, false, true, false), Held(2L), act(None, None, 1), None),
      rule(Each(None, false, false, true), IsP, act(None, None, 1), None),
    ],
    [(1L, 1L, 2L, "h"), (3L, 0L, 2L, "p")],
    "needs an order",
    by=[2L],
  )
  said(
    "each is told the total and dropped, by two rules",
    [
      rule(each, Sum(3L), act(None, Some(TheSum), 2), None),
      rule(each, NLess(1L), act(None, Some(TheSum), 2), None),
    ],
    [(1L, 1L, 1L, "h"), (3L, 0L, 1L, "p")],
    "needs an order",
    by=[4L],
    few=true,
  )
}

///|
/// One rule does the same to one stool for each of two causes: the second finds what the first has
/// done, whichever that is, and it comes to the same.
async test "one rule twice for one row comes to the same, though it goes by a total it moves itself" {
  whoever_is_first(
    "given the total it is counted in itself, twice",
    [r(ByK(1L, true), All, Some(TheSum), 0, None)],
    [(1L, 1L, 0L, "p"), (3L, 2L, 0L, "p")],
    "1 5 0 p, 3 2 0 p | 0",
    by=[1L, 1L],
  )
  whoever_is_first(
    "one more while the total is below four, twice",
    [r(ByK(1L, true), Sum(4L), Some(Plus(2L)), 0, None)],
    [(1L, 0L, 0L, "p"), (3L, 1L, 0L, "p")],
    "1 4 0 p, 3 1 0 p | 0",
    by=[1L, 1L],
  )
  // Two rules that do this are two, and each goes by what the other has moved.
  said(
    "two rules give two stools the total",
    [
      r(ByK(1L, true), All, Some(TheSum), 0, None),
      r(ByK(3L, true), All, Some(TheSum), 0, None),
    ],
    [(1L, 1L, 0L, "p"), (3L, 2L, 0L, "p")],
    "needs an order",
  )
}

///|
/// One rule, two causes: the first run changes a column of the row, so the second takes the other arm,
/// and only that one moves a total or gives the row a state. The row with the total is held before
/// anything is done all the same. The checks at random have found these four.
async test "the second run of a rule takes another arm because of the first" {
  let rule = (how : How, cond : C, yes : Act, other : Act?, place : Int32?) => {
    ({ how, cond, yes, other, place, } : R)
  }
  said(
    "the number of the second run is in the total",
    [
      rule(
        ByK(3L, true),
        MLess(3L),
        act(None, Some(PlusBy), 0),
        Some(act(Some(Plus(1L)), None, 0)),
        Some(0),
      ),
    ],
    [(1L, 2L, 1L, "p"), (3L, 3L, 1L, "p"), (5L, 0L, 1L, "p")],
    "1 2 1 p, 3 4 3 p, 5 0 1 p | 1",
    by=[2L, 2L],
    few=true,
    most=1L,
  )
  said(
    "the first run moves the total, and the second does not",
    [
      rule(
        ByK(1L, false),
        MLess(2L),
        act(Some(Plus(1L)), None, 0),
        Some(act(None, Some(By), 0)),
        Some(0),
      ),
    ],
    [(1L, 0L, 2L, "h"), (3L, 0L, 0L, "p")],
    "1 1 1 h, 3 0 0 p | 5",
    by=[1L, 2L],
    most=5L,
  )
  said(
    "the second run gives it the total and drops it",
    [
      rule(
        ByK(3L, true),
        MLess(3L),
        act(None, Some(PlusBy), 0),
        Some(act(Some(TheSum), Some(Plus(1L)), 2)),
        Some(0),
      ),
    ],
    [(1L, 3L, 2L, "p"), (3L, 2L, 2L, "h"), (5L, 1L, 1L, "h")],
    "1 3 2 p, 3 3 7 d, 5 1 1 h | 103",
    by=[4L, 2L],
    few=true,
    most=3L,
  )
  for first in [None, Some(0)] {
    said(
      if first is None {
        "the second run takes it, and nothing is said of who is first"
      } else {
        "the second run takes it"
      },
      [
        rule(
          OrMake(1L),
          MLess(1L),
          act(None, Some(Lit(1L)), 0),
          Some(act(Some(Lit(0L)), Some(TheSum), 1)),
          first,
        ),
        rule(ByK(3L, false), Counts(1L), act(None, None, 2), None, Some(2)),
        rule(
          ByK(6L, false),
          Sum(3L),
          act(Some(Plus(1L)), None, 2),
          Some(act(Some(Lit(2L)), Some(By), 2)),
          Some(1),
        ),
      ],
      [(1L, 2L, 0L, "p")],
      if first is None {
        "needs an order"
      } else {
        "1 0 2 h | 10001"
      },
      by=[2L, 3L],
      most=1L,
      though="1 0 2 h | 10001",
    )
  }
}

///|
/// Two bring a stool to the same, but one of them does something else to it as long as it is not there:
/// that is done only where this one is first.
async test "doing the same is no reason to say nothing where one may do something else before" {
  let rule = (how : How, cond : C, yes : Act, other : Act?, place : Int32?) => {
    ({ how, cond, yes, other, place, } : R)
  }
  let drop = act(None, None, 2)
  let more = act(Some(Plus(1L)), None, 0)
  for one in [(None, None), (Some(0), Some(1)), (Some(1), Some(0))] {
    let (a, b) = one
    said(
      "a new one gets one more while it is free, and is dropped, \{@debug.to_string(one)}",
      [
        rule(OrMake(6L), IsP, more, Some(drop), a),
        rule(OrMake(6L), MLess(1L), drop, None, b),
      ],
      [(1L, 2L, 2L, "p")],
      match a {
        None => "needs an order"
        Some(0) => "1 2 2 p, 6 1 0 d | 100"
        _ => "1 2 2 p, 6 0 0 d | 100"
      },
    )
  }
  said(
    "the same of one there is, that another may take before the two",
    [
      rule(ByK(1L, false), MLess(0L), act(None, None, 1), None, Some(0)),
      rule(ByK(1L, false), IsP, more, Some(drop), Some(1)),
      rule(ByK(1L, false), All, drop, None, Some(1)),
    ],
    [(1L, 2L, 0L, "p")],
    "needs an order",
  )
  // Of one row of the two sets both do the same, and of the other they do not.
  let all = Each(None, false, false, false)
  said(
    "one that is taken is dropped by both, and one that is free gets one more first",
    [rule(all, All, drop, None, None), rule(all, IsP, more, Some(drop), None)],
    [(1L, 0L, 0L, "h"), (3L, 0L, 0L, "p")],
    "needs an order",
  )
  // Where it may do nothing else before, it is the same whoever is first.
  whoever_is_first(
    "both drop it, each while it is free",
    [
      rule(ByK(1L, false), IsP, drop, None, None),
      rule(ByK(1L, false), All, drop, None, None),
    ],
    [(1L, 2L, 0L, "p")],
    "1 2 0 d | 100",
  )
}

///|
/// Two add to the total of a hall, and one of them reads it, but only where the second number of its stool is
/// not less than two. Whether it ever comes to that is no question here: it is the column that both have to do with, so
/// an order is asked for in each of these. Which of them is first is said then, and it comes to what it does by hand.
async test "an order is asked for where a total may be read, whatever the numbers are" {
  let reads_unless_small = (how : How, place : Int32?) => {
    (
      {
        how,
        cond: MLess(2L),
        yes: { n: Some(Plus(1L)), m: None, move_: 0, },
        other: Some({ n: Some(TheSum), m: None, move_: 0, }),
        place,
      } : R)
  }
  let gives = (how : How, m : V, place : Int32) => {
    (
      {
        how,
        cond: All,
        yes: { n: None, m: Some(m), move_: 0, },
        other: None,
        place: Some(place),
      } : R)
  }
  let adds = r(ByK(1L, true), All, Some(Plus(1L)), 0, None)
  let one = (1L, 0L, 0L, "p")
  for
    c in (
      [
        (
          "it makes the stool itself",
          [reads_unless_small(OrMake(7L), None)],
          [one],
        ),
        (
          "it makes the stool itself, and asks for the number that never changes of what has caused it",
          [{ ..reads_unless_small(OrMake(7L), None), cond: NBy, }],
          [one],
        ),
        (
          "the stool has been there, with a small number",
          [reads_unless_small(OrMake(7L), None)],
          [one, (7L, 0L, 0L, "p")],
        ),
        (
          "one before it has made the stool",
          [
            r(OrMake(7L), All, Some(Lit(3L)), 0, Some(0)),
            reads_unless_small(ByK(7L, true), Some(1)),
          ],
          [one],
        ),
        (
          "one before it has made the stool, and given it what the payload says",
          [gives(OrMake(7L), By, 0), reads_unless_small(ByK(7L, true), Some(1))],
          [one],
        ),
        (
          "one before it has given an old stool what the payload says",
          [
            gives(ByK(3L, true), By, 0),
            reads_unless_small(ByK(3L, true), Some(1)),
          ],
          [one, (3L, 0L, 4L, "p")],
        ),
      ] : Array[(String, Array[R], Array[(Int64, Int64, Int64, String)])]) {
    let (name, others, stools) = c
    let ones = [adds, ..others]
    on_both("\{name}, nothing said", "needs an order", store => {
      engine_does(store, ones, false, [1L], stools, 0L, false)
    })
    for at in [0, 9] {
      // The one that adds before the others, and after them.
      let ones = ones.mapi((i, one) => {
        ..one,
        place: Some(if i == 0 { at } else { i }),
      })
      guard all_orders(ones, [1L], stools, 0L, false) is [end] else {
        fail("\{name}: all is said, and by hand it comes to several")
      }
      on_both(name, end, store => {
        engine_does(store, ones, false, [1L], stools, 0L, false)
      })
    }
  }
}

///|
/// Two add to the total of a cabin, and one of them reads it for the second basket, but not where the condition
/// holds. The number of a basket never changes, and may tell that it holds: that is not gone by, and an order is asked
/// for as it is where the condition goes by what may change.
async test "an order is asked for though a number that never changes tells that the total is not read" {
  let baskets : Array[(Int64, Int64?, Int64?)] = [
    (1L, None, None),
    (2L, None, None),
  ]
  let gives_two : OnBaskets = {
    about: Named(0),
    asks: Any,
    yes: { holds: Gets(2L), makes: Nothing_, },
    second: None,
    other: None,
    place: Some(0),
  }
  for
    c in [
      ("its number is less than three", KLess(3L)),
      ("its number is not less than two", KLess(2L)),
      ("what may change is less than three", FewIn(3L)),
    ] {
    let (name, asks) = c
    let ones = (reads : Int32?, gives : Int32?) => {
      let reads_unless : OnBaskets = {
        about: Named(1),
        asks,
        yes: { holds: Gets(3L), makes: Nothing_, },
        second: None,
        other: Some({ holds: GetsSum, makes: Nothing_, }),
        place: reads,
      }
      [reads_unless, { ..gives_two, place: gives, }]
    }
    on_both("\{name}, nothing said", "needs an order", store => {
      baskets_by_engine(store, ones(None, Some(0)), baskets, true)
    })
    for places in [(0, 1), (1, 0)] {
      let ones = ones(Some(places.0), Some(places.1))
      guard baskets_every_way(ones, baskets) is [end] else {
        fail("\{name}: all is said, and by hand it comes to several")
      }
      on_both(name, end, store => baskets_by_engine(store, ones, baskets, true))
    }
  }
}
