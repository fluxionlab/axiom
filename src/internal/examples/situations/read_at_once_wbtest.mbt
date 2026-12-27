// What a rule reads may hang on something that another before it may change. Then nobody can tell beforehand which
// row it will be; yet of many that are done at once each reads what it would read if it were the first, and that is
// read for all of them together. Each of these was found by the copies made at random (`dispatch`), where every
// copy asked for its own.

///|
fn plain(finds : Finds, asks : Asks_, deed : Deed_, place : Int32?) -> OnShelf {
  { finds, asks, deed, new_: None, place, }
}

///|
/// Which shelf a book comes to stand on hangs on a number that the same rule may have changed for another cause, and
/// the last of that shelf is told anew.
fn on_one_shelf_or_the_other() -> Case {
  {
    ones: [
      {
        finds: Shelf_(Of(One), FirstOf),
        asks: Open_(Here, 2L),
        deed: { n: Some(SumOf), m: None, edit: false, move_: 1, },
        new_: Some({ on: Some(Of(Either(MostIs(1L)))), n: None, leads: ToHost, }),
        place: Some(0),
      },
    ],
    after: None,
    turn: ByShelf,
    books: [(1, 1L, 3L, 2L, "p", None), (2, 2L, 0L, 0L, "p", None)],
    most: [0L, 4L],
    by: 4L,
    edit: Some(2L),
    few: false,
  }
}

///|
/// The books of which shelf are counted hangs on such a number.
fn asks_of_one_or_the_other() -> Case {
  let sets = (n : Val?, m : Val?, move_ : Int32) => Deed_::{
    n,
    m,
    edit: false,
    move_,
  }
  {
    ones: [
      plain(
        Next(Either(ByIs(3L)), false),
        Told(ByIs(3L)),
        sets(None, Some(If_(OneHas(2L))), 0),
        None,
      ),
      plain(With(Here, Nr(20L), false), KUnder, sets(None, None, 1), Some(1)),
      plain(
        All_(Here, ByN(false), None, false, false),
        Open_(Of(Either(MostIs(3L))), 2L),
        sets(Some(MostOf), None, 3),
        Some(0),
      ),
    ],
    after: Some((ItsNumber, TellWas)),
    turn: ByWhatItHas(false),
    books: [
      (2, 1L, 2L, 2L, "h", None),
      (2, 2L, 0L, 0L, "p", None),
      (1, 3L, 0L, 2L, "h", None),
      (2, 4L, 2L, 2L, "h", None),
    ],
    most: [5L, 5L],
    by: 2L,
    edit: None,
    few: true,
  }
}

///|
/// So many rows may be made out of one another that they do not go into one statement: they are told beforehand, and
/// none of them is there yet, so nobody asks the database for them.
fn many_that_are_to_come() -> Case {
  {
    ones: [
      plain(
        Shelf_(Here, Is_(0L)),
        Told(OneHas(3L)),
        { n: None, m: Some(KOf), edit: false, move_: 0, },
        Some(0),
      ),
      plain(
        All_(Of(Two), ByNumber(true), None, false, false),
        KUnder,
        { n: Some(ByIt), m: Some(Is_(3L)), edit: true, move_: 1, },
        Some(1),
      ),
      {
        finds: All_(Here, ByNumber(false), Some(1), false, false),
        asks: Free,
        deed: {
          n: Some(OtherOne),
          m: Some(If_(MineIs(4L))),
          edit: false,
          move_: 0,
        },
        new_: Some({ on: Some(Of(Either(MostIs(2L)))), n: None, leads: ToHost, }),
        place: Some(2),
      },
    ],
    after: Some((Itself, AddIts)),
    turn: Unsaid,
    books: [(1, 1L, 2L, 2L, "p", None), (1, 2L, 1L, 2L, "p", None)],
    most: [2L, 1L],
    by: 3L,
    edit: None,
    few: false,
  }
}

///|
async test "what many read in their turns is read at once, though it cannot be told what it will be" {
  let wrong = []
  for
    one in [
      ("made on one shelf or the other", on_one_shelf_or_the_other()),
      ("asks of one shelf or the other", asks_of_one_or_the_other()),
      ("many that are to come", many_that_are_to_come()),
    ] {
    let (name, case) = one
    for set in [false, true] {
      let (got, _) = case.by_engine(@app.sqlite(":memory:"), set)
      let hand = case.by_hand(set)
      if !hand.contains(of_the_dispatch(got)) {
        wrong.push(
          "\{name}, by the set \{set}: \{got}, and by hand \{hand.join(" or ")}",
        )
      }
    }
  }
  assert_eq(wrong, [])
}
