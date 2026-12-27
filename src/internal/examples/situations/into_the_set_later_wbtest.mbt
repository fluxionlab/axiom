///|
/// A rule goes through the books of a shelf that have less than one, and changes them. Another makes a book with
/// one there and sets that to nought. If it is first, the new book is one of those. So it has to be said which is
/// first, just as where the book is made with nought at once.
async test "a new row that comes into the set of another only by what is done to it after its birth" {
  let through : OnShelf = {
    finds: All_(Of(Two), ByNumber(false), None, false, false),
    asks: NIs(1L),
    deed: { n: Some(Is_(7L)), m: None, edit: false, move_: 0, },
    new_: None,
    place: None,
  }
  let makes = (born : Int64) => OnShelf::{
    finds: Sure(Of(Two), Nr(1L), Is_(born)),
    asks: Any_,
    deed: { n: Some(Is_(0L)), m: None, edit: false, move_: 0, },
    new_: None,
    place: None,
  }
  let wrong = []
  for born in [0L, 1L] {
    for ones in [[through, makes(born)], [makes(born), through]] {
      for set in [false, true] {
        let case : Case = {
          ones,
          after: None,
          turn: Unsaid,
          books: [(1, 1L, 1L, 1L, "h", None), (2, 2L, 2L, 2L, "p", None)],
          most: [4L, 4L],
          by: 2L,
          edit: None,
          few: true,
        }
        let got = case.by_engine(@app.sqlite(":memory:"), set)
        if got != "needs an order" {
          wrong.push(
            "born with \{born}, \{if ones[0].place is None && ones[0].finds is Sure(_, _, _) { "made" } else { "gone through" }} listed first, asked by the \{if set { "set" } else { "arm" }}: it comes to \{got}; the two orders come to \{@debug.to_string(case.by_hand(set))}",
          )
        }
      }
    }
  }
  assert_eq(wrong, [])
  // If the one that goes through them is first, it finds none; else it finds the new one.
  for born in [0L, 1L] {
    for
      one in [
        (0, "1 1 1 1 h, 2 1 0 0 p, 2 2 2 2 p | 4, 1000004"),
        (2, "1 1 1 1 h, 2 1 7 0 p, 2 2 2 2 p | 4, 1000004"),
      ] {
      let case : Case = {
        ones: [
          { ..through, place: Some(one.0), },
          { ..makes(born), place: Some(1), },
        ],
        after: None,
        turn: ByShelf,
        books: [(1, 1L, 1L, 1L, "h", None), (2, 2L, 2L, 2L, "p", None)],
        most: [4L, 4L],
        by: 2L,
        edit: None,
        few: true,
      }
      case.is_("born with \{born}, gone through as \{one.0}", one.1)
    }
  }
}

///|
/// The same where it is not the rule that makes the book that sets it to nought, but one that is said to come
/// after that one. If the two are first, the new book is one of those that are gone through.
async test "a new row that comes into the set of another only by what a third does to it" {
  let changes = (finds : Finds, asks : Asks_, n : Int64, place : Int32?) => OnShelf::{
    finds,
    asks,
    deed: { n: Some(Is_(n)), m: None, edit: false, move_: 0, },
    new_: None,
    place,
  }
  let through = changes(
    All_(Of(Two), ByNumber(false), None, false, false),
    NIs(1L),
    7L,
    None,
  )
  let makes = changes(Sure(Of(Two), Nr(1L), Is_(1L)), Any_, 2L, Some(0))
  let after_it = (n : Int64) => {
    changes(With(Of(Two), Nr(1L), true), Any_, n, Some(1))
  }
  let case = (ones : Array[OnShelf]) => Case::{
    ones,
    after: None,
    turn: ByShelf,
    books: [(1, 1L, 1L, 1L, "h", None), (2, 2L, 2L, 2L, "p", None)],
    most: [4L, 4L],
    by: 2L,
    edit: None,
    few: true,
  }
  for n in [0L, 3L] {
    for ones in [[through, makes, after_it(n)], [after_it(n), makes, through]] {
      for set in [false, true] {
        on_both("set to \{n}, nothing said", "needs an order", store => {
          case(ones).by_engine(store, set)
        })
      }
    }
  }
  for
    one in [
      (0L, -1, "1 1 1 1 h, 2 1 0 0 p, 2 2 2 2 p | 4, 1000004"),
      (0L, 2, "1 1 1 1 h, 2 1 7 0 p, 2 2 2 2 p | 4, 1000004"),
      // It never comes to be among them.
      (3L, -1, "1 1 1 1 h, 2 1 3 0 p, 2 2 2 2 p | 4, 1000004"),
      (3L, 2, "1 1 1 1 h, 2 1 3 0 p, 2 2 2 2 p | 4, 1000004"),
    ] {
    let (n, place, expect) = one
    case([{ ..through, place: Some(place), }, makes, after_it(n)]).is_(
      "set to \{n}, gone through as \{place}",
      expect,
    )
  }
}
