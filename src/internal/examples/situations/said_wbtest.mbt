// Rules about the stools of a hall (`stools_wbtest.mbt`) of which it is said, or not, where they
// stand. What has to come of it is written out here and worked out by hand as well.

///|
fn r(how : How, cond : C, n : V?, move_ : Int32, place : Int32?) -> R {
  { how, cond, yes: { n, m: None, move_, }, other: None, place, }
}

///|
/// `expect` has to be what the engine does, and what every order comes to that is not said against;
/// where an order is asked for, there have to be orders that end differently.
async fn said(
  name : String,
  ones : Array[R],
  stools : Array[(Int64, Int64, Int64, String)],
  expect : String,
  by~ : Array[Int64] = [1L],
  few~ : Bool = false,
) -> Unit {
  let hand = all_orders(ones, by, stools, 0L, few)
  if expect == "needs an order" {
    guard hand.length() > 1 else {
      fail("\{name}: by hand it comes to \{@debug.to_string(hand)}")
    }
  } else {
    guard hand is [one] && one == expect else {
      fail(
        "\{name}: by hand it comes to \{@debug.to_string(hand)}, and not to \{expect}",
      )
    }
  }
  on_both(name, expect, store => {
    engine_does(store, ones, true, by, stools, 0L, few).0
  })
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
