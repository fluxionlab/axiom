// Four examples of what is worked out by hand where nobody sees what the others do (`put_together`), each of
// one thing that it has to see. With each: what it has to come to, and what an engine that is wrong there would
// come to, which has to be told.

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
/// Whether an engine that comes to this, going by what was there, is told to be wrong.
fn is_told(case : Case, got : String, later~ : Bool) -> Bool raise {
  let tries = Tries::new("by hand")
  ignore(
    tries.compare(
      (got, true),
      case.by_hand(false),
      said=false,
      together=case.together(false, later),
      asks=case.asks(false),
      "",
    ),
  )
  tries.wrong.length() > 0
}

///|
/// 1. A third comes after two of which nothing says who is first, and the one of these reads what the other writes.
/// Without it: not told (empty), so whatever an engine came to was let through.
async test "a third finds what the two before it have left, each by what it saw" {
  let books : Array[(Int32, Int64, Int64, Int64, String, Int32?)] = [
    (1, 1L, 1L, 0L, "p", None),
    (1, 2L, 4L, 0L, "p", None),
  ]
  let case = about_two(
    [
      (The(One, false), Any_, Some(Add_(1L)), None, 0, Some(0)),
      (The(Two, false), Any_, Some(NOfOne), None, 0, Some(0)),
      (The(Two, false), Any_, None, Some(NOfOne), 0, Some(1)),
    ],
    books,
  )
  let right = "1 1 2 0 p, 1 2 1 2 p | 5, 5"
  assert_eq(case.together(false, false), [right])
  assert_eq(case.asks(false), [])
  assert_eq(
    case.by_engine(@app.sqlite(":memory:"), false),
    (at_the_start(right), true),
  )
  assert_false(is_told(case, right, later=false))
  // The third finds nothing of the first; the second finds what the first has done, though nothing says so.
  for wrong in ["1 1 2 0 p, 1 2 1 1 p | 5, 5", "1 1 2 0 p, 1 2 2 2 p | 5, 5"] {
    assert_true(is_told(case, wrong, later=false), msg=wrong)
  }
}

///|
/// 2. Two each make a row of their own with one key, and give it other values. No two rules about books say that
/// so shortly, so the rows are written down here; it was found in the words of `every_born_wbtest.mbt`.
/// Without it: not told (empty), as soon as a cell that is not the same came before the one that says who has made it.
test "two that make a row each with one key are refused, whatever else they give it" {
  let row = (by : String, leads : String) => {
    let cells : Map[String, Cell_] = Map([])
    cells["20 st"] = T("p")
    cells["20 next"] = T(leads)
    cells["20 by"] = T(by)
    cells
  }
  let rows = (cells : Map[String, Cell_]) => Rows_::{
    cells,
    born: Map([]),
    keys: Map([]),
    totals: Map([]),
  }
  let after = (line : Array[Int32]) => {
    match line {
      [] => Some(rows(Map([])))
      [0] => Some(rows(row("0", "one")))
      [1] => Some(rows(row("1", "two")))
      _ => None
    }
  }
  // An engine that lets one of the two stand comes to something, and has to be refused.
  assert_true(put_together(2, (_, _) => false, after) is None)
}

///|
/// 3. Two add as much to one number, and the one of them goes by what the other writes beside it.
/// Without it: wrong. It took "added once" for right as well, as if both had set it to the same.
async test "two that add as much have both added" {
  let case = about_two(
    [
      (The(One, false), Any_, Some(Add_(1L)), Some(Is_(1L)), 0, None),
      (The(One, false), MIs(1L), Some(Add_(1L)), None, 0, None),
    ],
    [(1, 1L, 1L, 0L, "p", None), (1, 2L, 4L, 0L, "p", None)],
  )
  let right = "1 1 3 1 p, 1 2 4 0 p | 5, 5"
  assert_eq(case.together(false, false), [right])
  assert_eq(case.asks(false), [])
  assert_eq(case.by_engine(@app.sqlite(":memory:"), false), (right, true))
  assert_false(is_told(case, right, later=false))
  assert_true(is_told(case, "1 1 2 1 p, 1 2 4 0 p | 5, 5", later=false))
}

///|
/// 4. Two books are taken, and each then adds what it has to the next one, in an order nobody says: the second has
/// something else as soon as the first has done so. So it is in the second layer that one goes by what was.
/// Without it: not told (empty) for any layer but the first.
async test "in a later layer as well each goes by what it saw" {
  let case = about_two(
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
  )
  let right = "1 1 1 10 h, 1 2 2 10 h, 1 3 2 0 p | 20005, 5"
  assert_eq(case.together(false, true), [right])
  let later = Ref(false)
  assert_eq(
    case.by_engine(@app.sqlite(":memory:"), false, later~),
    (right, true),
  )
  assert_true(later.val)
  assert_false(is_told(case, right, later=true))
  // The second finds what the first has done, though nothing says so.
  assert_true(
    is_told(case, "1 1 1 10 h, 1 2 2 10 h, 1 3 3 0 p | 20005, 5", later=true),
  )
}
