// Three scenes in which nothing says who is first, though it matters or may matter: an order is asked for. And what
// comes of each once it is said of all.

///|
/// Three rules about two books, and nothing beside them.
fn about_two(
  ones : Array[(Finds, Asks_, Val?, Val?, Int32, Int32?)],
  books : Array[(Int32, Int64, Int64, Int64, String, Int32?)],
  after? : (Finds_then, Does_then),
  turn~ : Turn_ = ByShelf,
) -> Case {
  {
    ones: ones.map(x => {
      finds: x.0,
      asks: x.1,
      deed: { n: x.2, m: x.3, edit: false, move_: x.4, },
      new_: None,
      place: x.5,
    }),
    after,
    turn,
    books,
    most: [5L, 5L],
    by: 1L,
    edit: None,
    few: false,
  }
}

///|
/// With nothing said an order is asked for; once all is said it comes to `expect`, by hand and by the engine.
async fn Case::asked_and_said(
  self : Case,
  name : String,
  expect : String,
) -> Unit {
  let said = self.all_said()
  for set in [false, true] {
    on_both("\{name}, nothing said", "needs an order", store => {
      self.by_engine(store, set)
    })
    assert_eq(said.by_hand(set), [expect])
    on_both(name, expect, store => said.by_engine(store, set))
  }
}

///|
async test "a third comes after two of which nothing says who is first" {
  about_two(
    [
      (The(One, false), Any_, Some(Add_(1L)), None, 0, Some(0)),
      (The(Two, false), Any_, Some(NOfOne), None, 0, Some(0)),
      (The(Two, false), Any_, None, Some(NOfOne), 0, Some(1)),
    ],
    [(1, 1L, 1L, 0L, "p", None), (1, 2L, 4L, 0L, "p", None)],
  ).asked_and_said(
    "each reads what those before it have left", "1 1 2 0 p, 1 2 2 2 p | 5, 5",
  )
}

///|
/// Two add as much to one number, and the one of them goes by what the other writes beside it.
async test "two that add as much have both added" {
  about_two(
    [
      (The(One, false), Any_, Some(Add_(1L)), Some(Is_(1L)), 0, None),
      (The(One, false), MIs(1L), Some(Add_(1L)), None, 0, None),
    ],
    [(1, 1L, 1L, 0L, "p", None), (1, 2L, 4L, 0L, "p", None)],
  ).asked_and_said("the second finds one", "1 1 2 1 p, 1 2 4 0 p | 5, 5")
  about_two(
    [
      (The(One, false), MIs(1L), Some(Add_(1L)), None, 0, None),
      (The(One, false), Any_, Some(Add_(1L)), Some(Is_(1L)), 0, None),
    ],
    [(1, 1L, 1L, 0L, "p", None), (1, 2L, 4L, 0L, "p", None)],
  ).asked_and_said("the first finds none", "1 1 3 1 p, 1 2 4 0 p | 5, 5")
}

///|
/// Two books are taken, and each then adds what it has to the next one: the second has something else as soon as the
/// first has done so. So it is in the second layer that they meet.
async test "in a later layer as well it is asked who is first" {
  about_two(
    [
      (
        All_(Here, ByNumber(true), Some(2), false, false),
        Any_,
        None,
        None,
        1,
        None,
      ),
    ],
    [
      (1, 1L, 1L, 0L, "p", None),
      (1, 2L, 1L, 0L, "p", None),
      (1, 3L, 1L, 0L, "p", None),
    ],
    after=(NextNumber, AddIts),
    turn=Unsaid,
  ).asked_and_said(
    "the second finds what the first has done", "1 1 1 10 h, 1 2 2 10 h, 1 3 3 0 p | 20005, 5",
  )
}
