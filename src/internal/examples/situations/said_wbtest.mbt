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
async test "one rule twice for one row needs no order, though it goes by a total it moves itself" {
  said(
    "given the total it is counted in itself, twice",
    [r(ByK(1L, true), All, Some(TheSum), 0, None)],
    [(1L, 1L, 0L, "p"), (3L, 2L, 0L, "p")],
    "1 5 0 p, 3 2 0 p | 0",
    by=[1L, 1L],
  )
  said(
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
