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
        let got = case.by_engine(@app.sqlite(":memory:"), set).0
        if got != "needs an order" {
          wrong.push(
            "born with \{born}, \{if ones[0].place is None && ones[0].finds is Sure(_, _, _) { "made" } else { "gone through" }} listed first, asked by the \{if set { "set" } else { "arm" }}: it comes to \{got}; the two orders come to \{@debug.to_string(case.by_hand(set))}",
          )
        }
      }
    }
  }
  assert_eq(wrong, [])
}
