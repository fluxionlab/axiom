// What the random check of the shelves has once found wrong, in the engine or in what is worked out by hand. A
// seed makes other rules as soon as anything is changed in how they are made up; so they are written down.

///|
/// One of them, and the same with other numbers.
priv struct Kept {
  case : Case
  books : Array[(Int32, Int64, Int64, Int64, String, Int32?)]
  most : Array[Int64]
}

///|
/// By what it was found.
let kept : Array[(String, Array[Kept])] = [
  (
    "one makes a row in the set of another, or not, by which shelf it is on",
    [
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(2)),
              asks: Told(MostIs(2)),
              deed: { n: Some(SumOf), m: None, edit: false, move_: 0, },
              new_: Some({ on: Some(Of(One)), n: None, leads: Nowhere, }),
              place: None,
            },
            {
              finds: The(Two, false),
              asks: SumIs(1),
              deed: { n: Some(NOfOne), m: None, edit: false, move_: 0, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [(1, 1, 4, 2, "p", None), (2, 2, 2, 2, "h", None)],
          most: [5, 3],
          by: 3,
          edit: Some(0),
          few: false,
        },
        books: [(1, 1, 3, 0, "p", None), (2, 2, 4, 2, "h", None)],
        most: [4, 2],
      },
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, OtherOne),
              asks: Any_,
              deed: { n: Some(OtherOne), m: None, edit: true, move_: 2, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: None,
            },
            {
              finds: All_(Of(Two), ByNumber(true), Some(1), true, false),
              asks: Small,
              deed: { n: Some(SumOf), m: Some(LimOf), edit: false, move_: 0, },
              new_: Some({ on: None, n: Some(Is_(1)), leads: ToFirst, }),
              place: None,
            },
          ],
          after: Some((Lesser(ByN(true)), AddIts)),
          turn: ByShelf,
          books: [
            (1, 1, 4, 0, "p", None),
            (2, 2, 0, 1, "p", None),
            (1, 3, 1, 2, "p", Some(1)),
            (2, 4, 1, 1, "p", Some(1)),
          ],
          most: [3, 0],
          by: 4,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 4, 1, "p", None),
          (2, 2, 3, 2, "p", None),
          (1, 3, 4, 0, "p", Some(1)),
          (2, 4, 0, 0, "p", Some(1)),
        ],
        most: [0, 2],
      },
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(1)),
              asks: Told(OneHas(3)),
              deed: { n: Some(If_(MostIs(3))), m: None, edit: false, move_: 2, },
              new_: Some({
                on: Some(Of(Either(MostIs(2)))),
                n: None,
                leads: ToHost,
              }),
              place: Some(0),
            },
            {
              finds: All_(Here, ByN(false), None, false, false),
              asks: LastIs(3),
              deed: { n: Some(NOfOne), m: Some(NOfOne), edit: false, move_: 1, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: None,
            },
          ],
          after: Some((ItsNumber, Drop)),
          turn: ByShelf,
          books: [(1, 1, 3, 2, "p", None), (2, 2, 4, 0, "p", Some(0))],
          most: [0, 3],
          by: 2,
          edit: None,
          few: false,
        },
        books: [(1, 1, 3, 2, "p", None), (2, 2, 4, 0, "p", Some(0))],
        most: [0, 3],
      },
      {
        case: {
          ones: [
            {
              finds: The(One, false),
              asks: Any_,
              deed: { n: Some(Is_(3)), m: Some(LastOf), edit: true, move_: 0, },
              new_: Some({ on: Some(Here), n: None, leads: ToHost, }),
              place: Some(1),
            },
            {
              finds: All_(Of(Two), ByNumber(true), Some(1), false, false),
              asks: Judged_(false),
              deed: {
                n: Some(If_(MostIs(2))),
                m: Some(FirstOf),
                edit: false,
                move_: 1,
              },
              new_: Some({ on: None, n: Some(MostOfHere), leads: ToHost, }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 4, 1, "p", None),
            (2, 2, 4, 2, "p", None),
            (1, 3, 4, 2, "p", Some(0)),
          ],
          most: [3, 4],
          by: 3,
          edit: Some(3),
          few: false,
        },
        books: [
          (1, 1, 1, 2, "p", None),
          (2, 2, 0, 2, "p", None),
          (1, 3, 3, 1, "p", Some(0)),
        ],
        most: [0, 1],
      },
      {
        case: {
          ones: [
            {
              finds: The(One, false),
              asks: Any_,
              deed: { n: Some(Is_(2)), m: None, edit: false, move_: 0, },
              new_: Some({
                on: Some(Of(Either(MineIs(1)))),
                n: None,
                leads: ToHost,
              }),
              place: None,
            },
            {
              finds: With(Here, AsMost, false),
              asks: Open_(Of(Either(OneHas(4))), 2),
              deed: {
                n: Some(OtherOne),
                m: Some(OtherOne),
                edit: false,
                move_: 0,
              },
              new_: None,
              place: None,
            },
            {
              finds: All_(
                Of(Either(MostIs(2))),
                ByNumber(true),
                None,
                true,
                false,
              ),
              asks: KUnder,
              deed: { n: Some(SumOf), m: Some(NOfOne), edit: false, move_: 2, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: None,
            },
          ],
          after: Some((Lesser(ByNumber(false)), Drop)),
          turn: ByShelf,
          books: [
            (1, 1, 0, 0, "h", None),
            (2, 2, 1, 2, "p", None),
            (1, 3, 0, 1, "p", Some(0)),
            (2, 4, 2, 0, "p", Some(0)),
          ],
          most: [0, 1],
          by: 2,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 0, 0, "h", None),
          (2, 2, 1, 2, "p", None),
          (1, 3, 0, 1, "p", Some(0)),
          (2, 4, 2, 0, "p", Some(0)),
        ],
        most: [0, 1],
      },
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(1)),
              asks: Told(MineIs(3)),
              deed: { n: None, m: Some(Is_(3)), edit: false, move_: 0, },
              new_: Some({ on: Some(Here), n: None, leads: Nowhere, }),
              place: Some(1),
            },
            {
              finds: The(Two, false),
              asks: Judged_(true),
              deed: { n: Some(LimOf), m: None, edit: true, move_: 2, },
              new_: Some({ on: None, n: Some(Is_(0)), leads: Nowhere, }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 4, 0, "h", None),
            (2, 2, 1, 0, "h", None),
            (2, 3, 0, 1, "p", Some(0)),
          ],
          most: [0, 2],
          by: 2,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 4, 0, "h", None),
          (2, 2, 4, 2, "h", None),
          (2, 3, 2, 0, "p", Some(0)),
        ],
        most: [1, 5],
      },
    ],
  ),
  (
    "a book that is looked for by a number that has just changed is held when it is found",
    [
      {
        case: {
          ones: [
            {
              finds: The(One, false),
              asks: Any_,
              deed: { n: Some(Is_(3)), m: None, edit: false, move_: 0, },
              new_: None,
              place: None,
            },
            {
              finds: All_(Of(One), ByNumber(false), None, true, false),
              asks: NIs(1),
              deed: { n: None, m: None, edit: false, move_: 1, },
              new_: Some({
                on: Some(Of(Either(OneHas(4)))),
                n: Some(NOfOne),
                leads: Nowhere,
              }),
              place: None,
            },
          ],
          after: Some((ItsNumber, Drop)),
          turn: ByWhatItHas(true),
          books: [
            (2, 1, 0, 1, "p", None),
            (2, 2, 4, 2, "h", None),
            (2, 3, 4, 2, "h", None),
            (1, 4, 1, 0, "p", Some(0)),
          ],
          most: [4, 1],
          by: 1,
          edit: Some(3),
          few: true,
        },
        books: [
          (2, 1, 0, 1, "p", None),
          (2, 2, 3, 0, "h", None),
          (2, 3, 4, 2, "h", None),
          (1, 4, 4, 2, "p", Some(0)),
        ],
        most: [2, 1],
      },
      {
        case: {
          ones: [
            {
              finds: Sure(Here, Nr(7), KOf),
              asks: Any_,
              deed: { n: Some(NOfOne), m: None, edit: true, move_: 1, },
              new_: Some({ on: None, n: Some(OtherOne), leads: ToFirst, }),
              place: Some(0),
            },
          ],
          after: Some((ItsNumber, Drop)),
          turn: ByItsNumber(false),
          books: [
            (1, 1, 3, 2, "p", None),
            (2, 2, 4, 1, "p", None),
            (1, 3, 4, 0, "h", None),
          ],
          most: [3, 2],
          by: 2,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 3, 2, "p", None),
          (2, 2, 4, 1, "p", None),
          (1, 3, 4, 0, "h", None),
        ],
        most: [3, 2],
      },
    ],
  ),
  (
    "the rows of a set in no order find nothing of each other",
    [
      {
        case: {
          ones: [
            {
              finds: All_(Of(One), AnyOrder, None, false, false),
              asks: Any_,
              deed: {
                n: Some(SumOf),
                m: Some(If_(MostIs(1))),
                edit: true,
                move_: 2,
              },
              new_: None,
              place: None,
            },
          ],
          after: Some((Led, Drop)),
          turn: Unsaid,
          books: [
            (2, 1, 0, 2, "p", None),
            (2, 2, 2, 2, "p", Some(0)),
            (2, 3, 3, 2, "h", None),
            (2, 4, 4, 2, "p", None),
          ],
          most: [4, 5],
          by: 1,
          edit: Some(1),
          few: true,
        },
        books: [
          (2, 1, 0, 2, "p", None),
          (2, 2, 2, 2, "p", Some(0)),
          (2, 3, 3, 2, "h", None),
          (2, 4, 4, 2, "p", None),
        ],
        most: [4, 5],
      },
    ],
  ),
  (
    "what the payload says is written goes by no total",
    [
      {
        case: {
          ones: [
            {
              finds: Next(Two, false),
              asks: Any_,
              deed: { n: None, m: Some(SumOf), edit: true, move_: 2, },
              new_: None,
              place: None,
            },
            {
              finds: Sure(Here, Nr(2), MostOfHere),
              asks: Open_(Of(One), 2),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [(1, 1, 2, 0, "p", None), (2, 2, 4, 0, "h", Some(0))],
          most: [5, 0],
          by: 1,
          edit: None,
          few: false,
        },
        books: [(1, 1, 1, 2, "p", None), (2, 2, 1, 2, "h", Some(0))],
        most: [3, 2],
      },
      {
        case: {
          ones: [
            {
              finds: The(Either(MostIs(3)), false),
              asks: Any_,
              deed: { n: None, m: Some(SumOf), edit: true, move_: 2, },
              new_: None,
              place: None,
            },
            {
              finds: The(Either(MostIs(2)), false),
              asks: HeldIs(2),
              deed: { n: Some(ByIt), m: None, edit: false, move_: 0, },
              new_: None,
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (2, 1, 2, 0, "p", None),
            (2, 2, 4, 1, "p", None),
            (1, 3, 4, 2, "p", None),
          ],
          most: [0, 4],
          by: 3,
          edit: Some(2),
          few: false,
        },
        books: [
          (2, 1, 2, 0, "p", None),
          (2, 2, 4, 1, "p", None),
          (1, 3, 4, 2, "p", None),
        ],
        most: [0, 4],
      },
      {
        case: {
          ones: [
            {
              finds: The(One, false),
              asks: Any_,
              deed: { n: Some(Is_(4)), m: None, edit: false, move_: 0, },
              new_: None,
              place: None,
            },
            {
              finds: The(One, false),
              asks: Roomy,
              deed: { n: None, m: Some(LastOf), edit: true, move_: 2, },
              new_: None,
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 3, 1, "p", None),
            (2, 2, 1, 2, "p", None),
            (2, 3, 0, 0, "p", Some(1)),
          ],
          most: [4, 1],
          by: 2,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 3, 1, "p", None),
          (2, 2, 1, 2, "p", None),
          (2, 3, 0, 0, "p", Some(1)),
        ],
        most: [4, 1],
      },
    ],
  ),
  (
    "one of two finds nothing of what is only before the other",
    [
      {
        case: {
          ones: [
            {
              finds: Shelf_(Of(Either(OneHas(3))), ByIt),
              asks: NIs(4),
              deed: { n: None, m: None, edit: false, move_: 1, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: None,
            },
            {
              finds: The(Either(OneHas(4)), false),
              asks: Judged_(false),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(0),
            },
            {
              finds: All_(Of(Either(MostIs(5))), AnyOrder, None, false, false),
              asks: Any_,
              deed: { n: Some(If_(MostIs(4))), m: None, edit: false, move_: 0, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: Some(1),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 2, 1, "p", None),
            (2, 2, 0, 2, "p", None),
            (2, 3, 2, 1, "h", None),
          ],
          most: [0, 4],
          by: 4,
          edit: Some(2),
          few: true,
        },
        books: [
          (1, 1, 2, 1, "p", None),
          (2, 2, 0, 2, "p", None),
          (2, 3, 2, 1, "h", None),
        ],
        most: [0, 4],
      },
    ],
  ),
  (
    "whether a new one is in a set of another hangs on what it is born with",
    [
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(4)),
              asks: Free,
              deed: {
                n: Some(OtherOne),
                m: Some(FirstOf),
                edit: true,
                move_: 0,
              },
              new_: None,
              place: None,
            },
            {
              finds: All_(Here, ByN(false), None, false, false),
              asks: NIs(4),
              deed: { n: Some(MostOfHere), m: None, edit: false, move_: 1, },
              new_: None,
              place: None,
            },
            {
              finds: The(Two, true),
              asks: Any_,
              deed: { n: Some(Is_(0)), m: None, edit: true, move_: 0, },
              new_: Some({ on: Some(Here), n: Some(FirstOf), leads: Nowhere, }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 4, 2, "p", None),
            (2, 2, 1, 2, "h", None),
            (1, 3, 0, 0, "p", None),
          ],
          most: [1, 1],
          by: 3,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 4, 1, "p", None),
          (2, 2, 4, 0, "h", None),
          (1, 3, 3, 2, "p", None),
        ],
        most: [1, 5],
      },
    ],
  ),
  (
    "what a new one would get is asked for only where one is made",
    [
      {
        case: {
          ones: [
            {
              finds: The(One, false),
              asks: Any_,
              deed: { n: Some(Is_(1)), m: Some(Is_(0)), edit: false, move_: 3, },
              new_: None,
              place: Some(0),
            },
            {
              finds: Sure(Here, Nr(3), NOfOne),
              asks: NIs(1),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(1),
            },
            {
              finds: The(Two, false),
              asks: Any_,
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(1),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 2, 0, "p", None),
            (2, 2, 3, 2, "p", None),
            (1, 3, 0, 1, "p", None),
            (2, 4, 1, 1, "h", None),
          ],
          most: [2, 2],
          by: 1,
          edit: Some(0),
          few: false,
        },
        books: [
          (1, 1, 4, 0, "p", None),
          (2, 2, 4, 2, "p", None),
          (1, 3, 0, 1, "p", None),
          (2, 4, 1, 1, "h", None),
        ],
        most: [3, 1],
      },
    ],
  ),
  (
    "a new one to which nothing is done is asked for no total",
    [
      {
        case: {
          ones: [
            {
              finds: All_(Of(Either(OneHas(4))), AnyOrder, None, false, true),
              asks: Any_,
              deed: { n: Some(FirstOf), m: None, edit: false, move_: 0, },
              new_: Some({ on: Some(Here), n: None, leads: ToFirst, }),
              place: None,
            },
            {
              finds: Sure(Here, Nr(2), Is_(2)),
              asks: NIs(2),
              deed: { n: Some(Is_(0)), m: Some(SumOf), edit: false, move_: 0, },
              new_: None,
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 4, 0, "p", None),
            (2, 2, 1, 0, "h", Some(0)),
            (1, 3, 3, 2, "h", Some(1)),
            (1, 4, 3, 0, "p", None),
          ],
          most: [0, 0],
          by: 3,
          edit: Some(1),
          few: false,
        },
        books: [
          (1, 1, 4, 1, "p", None),
          (2, 2, 3, 1, "h", Some(0)),
          (1, 3, 2, 2, "h", Some(1)),
          (1, 4, 3, 1, "p", None),
        ],
        most: [1, 5],
      },
      {
        case: {
          ones: [
            {
              finds: All_(
                Of(Either(MostIs(2))),
                ByNumber(false),
                Some(2),
                true,
                false,
              ),
              asks: Any_,
              deed: { n: None, m: None, edit: false, move_: 2, },
              new_: Some({ on: Some(Of(One)), n: None, leads: Nowhere, }),
              place: None,
            },
            {
              finds: Shelf_(Of(Either(OneHas(4))), NOfOne),
              asks: Any_,
              deed: { n: None, m: None, edit: true, move_: 0, },
              new_: None,
              place: None,
            },
            {
              finds: Sure(Here, Nr(2), KOf),
              asks: NIs(2),
              deed: {
                n: Some(SumOf),
                m: Some(OtherOne),
                edit: false,
                move_: 0,
              },
              new_: Some({ on: None, n: Some(ByIt), leads: ToHost, }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 1, 1, "p", None),
            (2, 2, 0, 0, "h", None),
            (2, 3, 0, 0, "p", None),
            (2, 4, 1, 2, "p", None),
          ],
          most: [0, 3],
          by: 4,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 1, 1, "p", None),
          (2, 2, 0, 0, "h", None),
          (2, 3, 0, 0, "p", None),
          (2, 4, 1, 2, "p", None),
        ],
        most: [0, 3],
      },
    ],
  ),
  (
    "what comes of a book found late is found late as well",
    [
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(2)),
              asks: HeldIs(1),
              deed: { n: None, m: Some(LimOf), edit: true, move_: 1, },
              new_: Some({ on: None, n: None, leads: ToHost, }),
              place: Some(0),
            },
            {
              finds: Sure(Of(Either(MostIs(1))), AsMost, If_(MostIs(4))),
              asks: JustMade,
              deed: { n: None, m: None, edit: false, move_: 1, },
              new_: None,
              place: Some(1),
            },
            {
              finds: Shelf_(Here, MostOf),
              asks: KUnder,
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(2),
            },
          ],
          after: Some((NextNumber, TellWas)),
          turn: ByWhatItHas(true),
          books: [
            (1, 1, 3, 2, "h", None),
            (2, 2, 3, 1, "p", None),
            (1, 3, 4, 2, "p", Some(1)),
          ],
          most: [0, 3],
          by: 1,
          edit: Some(2),
          few: true,
        },
        books: [
          (1, 1, 3, 2, "h", None),
          (2, 2, 3, 1, "p", None),
          (1, 3, 4, 2, "p", Some(1)),
        ],
        most: [0, 3],
      },
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(3)),
              asks: Roomy,
              deed: { n: Some(LastOf), m: Some(KOf), edit: false, move_: 0, },
              new_: None,
              place: Some(0),
            },
            {
              finds: With(Of(Either(MostIs(5))), AsMost, false),
              asks: Any_,
              deed: { n: Some(MostOf), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(1),
            },
          ],
          after: Some((NextNumber, TellWas)),
          turn: ByShelf,
          books: [
            (1, 1, 2, 2, "p", None),
            (2, 2, 4, 0, "h", None),
            (2, 3, 4, 0, "p", None),
            (1, 4, 4, 1, "h", None),
          ],
          most: [4, 5],
          by: 4,
          edit: Some(0),
          few: true,
        },
        books: [
          (1, 1, 2, 2, "p", None),
          (2, 2, 4, 0, "h", None),
          (2, 3, 4, 0, "p", None),
          (1, 4, 4, 1, "h", None),
        ],
        most: [4, 5],
      },
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(3)),
              asks: Judged_(false),
              deed: { n: Some(NOfOne), m: None, edit: false, move_: 1, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: Some(0),
            },
            {
              finds: Next(One, false),
              asks: Any_,
              deed: { n: Some(ByIt), m: Some(NOfOne), edit: false, move_: 1, },
              new_: Some({ on: Some(Here), n: Some(LastOf), leads: Nowhere, }),
              place: Some(1),
            },
            {
              finds: With(Of(Two), AsMost, false),
              asks: Any_,
              deed: { n: None, m: Some(NOfOne), edit: false, move_: 0, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: Some(2),
            },
          ],
          after: Some((ItsNumber, Drop)),
          turn: ByShelf,
          books: [
            (1, 1, 4, 2, "p", None),
            (2, 2, 4, 1, "p", None),
            (2, 3, 4, 1, "p", None),
            (1, 4, 0, 1, "h", None),
          ],
          most: [5, 3],
          by: 4,
          edit: Some(2),
          few: false,
        },
        books: [
          (1, 1, 4, 2, "p", None),
          (2, 2, 4, 1, "p", None),
          (2, 3, 4, 1, "p", None),
          (1, 4, 0, 1, "h", None),
        ],
        most: [5, 3],
      },
    ],
  ),
  (
    "one that is removed is not written, and no other is made of it",
    [
      {
        case: {
          ones: [
            {
              finds: The(Either(MostIs(1)), false),
              asks: Any_,
              deed: { n: None, m: Some(FirstOf), edit: false, move_: 3, },
              new_: None,
              place: Some(0),
            },
            {
              finds: Shelf_(Here, Is_(0)),
              asks: LastIs(4),
              deed: {
                n: Some(Add_(2)),
                m: Some(Is_(1)),
                edit: false,
                move_: 2,
              },
              new_: None,
              place: Some(0),
            },
            {
              finds: The(Two, false),
              asks: Any_,
              deed: { n: Some(FirstOf), m: None, edit: false, move_: 3, },
              new_: Some({ on: Some(Here), n: Some(SumOf), leads: Nowhere, }),
              place: Some(0),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [(1, 1, 4, 0, "h", None), (1, 2, 2, 1, "h", None)],
          most: [3, 5],
          by: 2,
          edit: Some(3),
          few: true,
        },
        books: [(1, 1, 2, 0, "h", None), (1, 2, 3, 0, "h", None)],
        most: [4, 5],
      },
    ],
  ),
  (
    "a number that cannot be told is looked for when it is there",
    [
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(3)),
              asks: Any_,
              deed: { n: Some(MostOf), m: Some(Is_(3)), edit: false, move_: 2, },
              new_: Some({ on: Some(Here), n: Some(KOf), leads: Nowhere, }),
              place: Some(1),
            },
            {
              finds: Sure(Of(One), AsOne, MostOfHere),
              asks: Small,
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 1, },
              new_: None,
              place: Some(1),
            },
            {
              finds: Next(One, false),
              asks: KUnderLim,
              deed: { n: None, m: Some(LastOf), edit: false, move_: 0, },
              new_: Some({ on: Some(Here), n: None, leads: ToFirst, }),
              place: None,
            },
          ],
          after: Some((ItsNumber, TellWas)),
          turn: ByShelf,
          books: [
            (1, 1, 2, 1, "p", None),
            (2, 2, 3, 2, "p", None),
            (2, 3, 2, 2, "h", Some(1)),
          ],
          most: [0, 3],
          by: 2,
          edit: Some(1),
          few: false,
        },
        books: [
          (1, 1, 2, 1, "p", None),
          (2, 2, 3, 2, "p", None),
          (2, 3, 2, 2, "h", Some(1)),
        ],
        most: [0, 3],
      },
      {
        case: {
          ones: [
            {
              finds: All_(Of(Two), ByN(true), Some(2), false, false),
              asks: Any_,
              deed: { n: Some(ByIt), m: Some(ByIt), edit: true, move_: 0, },
              new_: None,
              place: Some(0),
            },
            {
              finds: Sure(Of(One), AsOne, LastOf),
              asks: NIs(2),
              deed: { n: Some(MostOf), m: Some(FirstOf), edit: true, move_: 1, },
              new_: None,
              place: Some(1),
            },
          ],
          after: Some((NextNumber, TellWas)),
          turn: ByShelf,
          books: [(1, 1, 0, 2, "p", None), (2, 2, 2, 1, "p", None)],
          most: [3, 5],
          by: 1,
          edit: None,
          few: true,
        },
        books: [(1, 1, 0, 2, "p", None), (2, 2, 2, 1, "p", None)],
        most: [3, 5],
      },
      {
        case: {
          ones: [
            {
              finds: All_(
                Of(Either(MostIs(5))),
                ByNumber(true),
                None,
                false,
                false,
              ),
              asks: NIs(2),
              deed: { n: Some(SumOf), m: Some(SumOf), edit: false, move_: 1, },
              new_: Some({ on: None, n: Some(LastOf), leads: ToFirst, }),
              place: Some(0),
            },
          ],
          after: Some((ItsNumber, TellSum)),
          turn: ByItsNumber(true),
          books: [
            (1, 1, 0, 1, "p", None),
            (1, 2, 2, 2, "h", None),
            (2, 3, 4, 0, "p", None),
          ],
          most: [4, 5],
          by: 4,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 0, 1, "p", None),
          (1, 2, 2, 2, "h", None),
          (2, 3, 4, 0, "p", None),
        ],
        most: [4, 5],
      },
    ],
  ),
  (
    held_first,
    [
      {
        case: {
          ones: [
            {
              finds: All_(Here, AnyOrder, None, false, false),
              asks: Any_,
              deed: { n: Some(If_(OneHas(4))), m: None, edit: false, move_: 1, },
              new_: None,
              place: Some(0),
            },
            {
              finds: Sure(Of(Two), AsOne, FirstOf),
              asks: KUnder,
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: Some({ on: None, n: Some(If_(MineIs(4))), leads: ToFirst, }),
              place: Some(1),
            },
          ],
          after: Some((NextNumber, Another)),
          turn: ByItsNumber(true),
          books: [
            (1, 1, 2, 1, "p", None),
            (2, 2, 2, 1, "p", None),
            (2, 3, 0, 1, "p", None),
            (1, 4, 0, 2, "p", Some(2)),
          ],
          most: [2, 5],
          by: 3,
          edit: Some(0),
          few: false,
        },
        books: [
          (1, 1, 2, 1, "p", None),
          (2, 2, 2, 1, "p", None),
          (2, 3, 0, 1, "p", None),
          (1, 4, 0, 2, "p", Some(2)),
        ],
        most: [2, 5],
      },
      {
        case: {
          ones: [
            {
              finds: The(One, false),
              asks: Any_,
              deed: {
                n: Some(Is_(0)),
                m: Some(If_(MostIs(4))),
                edit: false,
                move_: 0,
              },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: Some(0),
            },
            {
              finds: Sure(Of(Two), AsOne, LimOf),
              asks: Small,
              deed: { n: None, m: Some(Add_(2)), edit: false, move_: 0, },
              new_: None,
              place: Some(1),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 2, 2, "p", None),
            (2, 2, 1, 2, "p", None),
            (1, 3, 2, 2, "p", None),
            (1, 4, 4, 2, "p", None),
          ],
          most: [4, 4],
          by: 4,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 2, 2, "p", None),
          (2, 2, 1, 2, "p", None),
          (1, 3, 2, 2, "p", None),
          (1, 4, 4, 2, "p", None),
        ],
        most: [4, 4],
      },
      {
        case: {
          ones: [
            {
              finds: Sure(Of(Either(OneHas(3))), AsOne, FirstOf),
              asks: Told(MostIs(2)),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 1, },
              new_: None,
              place: None,
            },
          ],
          after: Some((NextNumber, TellSum)),
          turn: ByItsNumber(false),
          books: [
            (1, 1, 0, 1, "p", None),
            (2, 2, 1, 1, "p", Some(0)),
            (2, 3, 4, 0, "p", None),
          ],
          most: [5, 2],
          by: 2,
          edit: None,
          few: false,
        },
        books: [
          (1, 1, 0, 1, "p", None),
          (2, 2, 1, 1, "p", Some(0)),
          (2, 3, 4, 0, "p", None),
        ],
        most: [5, 2],
      },
      {
        case: {
          ones: [
            {
              finds: All_(Here, ByNumber(true), None, false, false),
              asks: NIs(2),
              deed: { n: Some(NOfOne), m: Some(LastOf), edit: false, move_: 2, },
              new_: None,
              place: Some(0),
            },
            {
              finds: All_(Of(One), AnyOrder, None, false, false),
              asks: Any_,
              deed: { n: Some(LimOf), m: None, edit: true, move_: 1, },
              new_: None,
              place: Some(1),
            },
            {
              finds: Sure(Of(Two), AsOne, ByIt),
              asks: Small,
              deed: { n: Some(LimOf), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(2),
            },
          ],
          after: Some((Led, Another)),
          turn: ByWhatItHas(false),
          books: [(1, 1, 2, 1, "p", None), (2, 2, 4, 2, "h", None)],
          most: [4, 0],
          by: 1,
          edit: Some(3),
          few: true,
        },
        books: [(1, 1, 2, 1, "p", None), (2, 2, 4, 2, "h", None)],
        most: [4, 0],
      },
      {
        case: {
          ones: [
            {
              finds: Sure(Here, Nr(7), Is_(3)),
              asks: Any_,
              deed: { n: Some(Is_(3)), m: Some(SumOf), edit: false, move_: 0, },
              new_: None,
              place: Some(0),
            },
            {
              finds: All_(Here, ByN(true), None, false, false),
              asks: MIs(2),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(1),
            },
            {
              finds: With(Of(Either(MostIs(1))), AsOne, false),
              asks: Told(OneHas(2)),
              deed: { n: Some(LastOf), m: None, edit: false, move_: 1, },
              new_: Some({ on: Some(Of(Two)), n: Some(KOf), leads: Nowhere, }),
              place: Some(2),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 0, 0, "p", None),
            (2, 2, 2, 1, "p", Some(0)),
            (1, 3, 1, 1, "h", None),
            (1, 4, 4, 2, "p", Some(0)),
          ],
          most: [3, 2],
          by: 2,
          edit: Some(2),
          few: false,
        },
        books: [
          (1, 1, 0, 0, "p", None),
          (2, 2, 2, 1, "p", Some(0)),
          (1, 3, 1, 1, "h", None),
          (1, 4, 4, 2, "p", Some(0)),
        ],
        most: [3, 2],
      },
      {
        case: {
          ones: [
            {
              finds: With(Of(Either(MineIs(4))), Nr(2), false),
              asks: Roomy,
              deed: { n: Some(LastOf), m: None, edit: false, move_: 1, },
              new_: None,
              place: None,
            },
          ],
          after: Some((ItsNumber, TellSum)),
          turn: ByShelf,
          books: [
            (1, 1, 3, 1, "p", None),
            (1, 2, 4, 2, "p", None),
            (1, 3, 1, 2, "p", Some(1)),
          ],
          most: [5, 5],
          by: 1,
          edit: Some(3),
          few: false,
        },
        books: [
          (1, 1, 3, 1, "p", None),
          (1, 2, 4, 2, "p", None),
          (1, 3, 1, 2, "p", Some(1)),
        ],
        most: [5, 5],
      },
      {
        case: {
          ones: [
            {
              finds: Shelf_(Of(Either(OneHas(3))), Is_(2)),
              asks: SumIs(2),
              deed: { n: Some(KOf), m: Some(NOfOne), edit: false, move_: 0, },
              new_: Some({
                on: Some(Of(Either(ByIs(3)))),
                n: Some(If_(MostIs(2))),
                leads: Nowhere,
              }),
              place: Some(0),
            },
            {
              finds: Sure(Of(Either(MineIs(1))), Nr(20), SumOf),
              asks: Any_,
              deed: { n: None, m: None, edit: false, move_: 1, },
              new_: Some({ on: Some(Of(One)), n: Some(Is_(1)), leads: Nowhere, }),
              place: Some(1),
            },
          ],
          after: Some((Lesser(ByNumber(false)), TellWas)),
          turn: Unsaid,
          books: [(1, 1, 1, 1, "h", None), (1, 2, 2, 1, "p", None)],
          most: [0, 0],
          by: 1,
          edit: Some(2),
          few: false,
        },
        books: [(1, 1, 1, 1, "h", None), (1, 2, 2, 1, "p", None)],
        most: [0, 0],
      },
    ],
  ),
  (
    "a rule that makes its row goes on by what that has changed",
    [
      {
        case: {
          ones: [
            {
              finds: Sure(Of(Two), Nr(7), MostOfHere),
              asks: LastIs(3),
              deed: { n: None, m: None, edit: false, move_: 1, },
              new_: Some({
                on: Some(Here),
                n: Some(If_(MostIs(2))),
                leads: Nowhere,
              }),
              place: Some(0),
            },
            {
              finds: With(Of(Either(MostIs(3))), Nr(2), false),
              asks: Any_,
              deed: { n: Some(ByIt), m: None, edit: false, move_: 3, },
              new_: Some({ on: Some(Here), n: None, leads: ToFirst, }),
              place: Some(1),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 3, 0, "p", None),
            (2, 2, 3, 1, "h", Some(0)),
            (1, 3, 2, 1, "p", None),
          ],
          most: [1, 1],
          by: 3,
          edit: Some(1),
          few: false,
        },
        books: [
          (1, 1, 3, 0, "p", None),
          (2, 2, 3, 1, "h", Some(0)),
          (1, 3, 2, 1, "p", None),
        ],
        most: [1, 1],
      },
      {
        case: {
          ones: [
            {
              finds: Shelf_(Here, Is_(4)),
              asks: Any_,
              deed: { n: None, m: None, edit: false, move_: 1, },
              new_: None,
              place: Some(0),
            },
            {
              finds: Sure(Here, Nr(20), Add_(2)),
              asks: LastIs(2),
              deed: { n: Some(Is_(0)), m: None, edit: true, move_: 0, },
              new_: Some({
                on: Some(Of(Either(MostIs(3)))),
                n: Some(KOf),
                leads: Nowhere,
              }),
              place: Some(1),
            },
          ],
          after: Some((Led, TellWas)),
          turn: ByShelf,
          books: [
            (2, 1, 2, 2, "p", None),
            (2, 2, 3, 0, "p", None),
            (1, 3, 1, 0, "p", None),
            (1, 4, 2, 0, "p", Some(2)),
          ],
          most: [2, 2],
          by: 1,
          edit: None,
          few: false,
        },
        books: [
          (2, 1, 2, 2, "p", None),
          (2, 2, 3, 0, "p", None),
          (1, 3, 1, 0, "p", None),
          (1, 4, 2, 0, "p", Some(2)),
        ],
        most: [2, 2],
      },
    ],
  ),
  (
    told_to_an_end,
    [
      {
        case: {
          ones: [
            {
              finds: All_(Here, ByNumber(false), None, false, false),
              asks: NIs(2),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: Some({
                on: Some(Of(Either(OneHas(4)))),
                n: Some(NOfOne),
                leads: ToHost,
              }),
              place: None,
            },
            {
              finds: Sure(Here, Nr(7), Is_(2)),
              asks: Any_,
              deed: { n: Some(LimOf), m: None, edit: true, move_: 0, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: None,
            },
            {
              finds: All_(Here, ByN(true), None, false, false),
              asks: Judged_(true),
              deed: { n: None, m: Some(FirstOf), edit: false, move_: 1, },
              new_: Some({
                on: Some(Of(Either(MineIs(3)))),
                n: None,
                leads: ToHost,
              }),
              place: None,
            },
          ],
          after: Some((Lesser(ByN(true)), Another)),
          turn: ByShelf,
          books: [
            (1, 1, 0, 0, "h", None),
            (1, 2, 1, 2, "h", None),
            (2, 3, 4, 0, "p", Some(0)),
            (1, 4, 4, 1, "p", None),
          ],
          most: [3, 2],
          by: 2,
          edit: Some(2),
          few: true,
        },
        books: [
          (1, 1, 0, 0, "h", None),
          (1, 2, 1, 2, "h", None),
          (2, 3, 4, 0, "p", Some(0)),
          (1, 4, 4, 1, "p", None),
        ],
        most: [3, 2],
      },
      {
        case: {
          ones: [
            {
              finds: All_(Here, ByNumber(false), None, false, false),
              asks: NIs(2),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: Some({
                on: Some(Of(Either(OneHas(4)))),
                n: Some(NOfOne),
                leads: ToHost,
              }),
              place: Some(0),
            },
            {
              finds: Sure(Here, Nr(7), Is_(2)),
              asks: Any_,
              deed: { n: Some(LimOf), m: None, edit: true, move_: 0, },
              new_: Some({ on: None, n: None, leads: Nowhere, }),
              place: Some(1),
            },
            {
              finds: All_(Here, ByN(true), None, false, false),
              asks: Judged_(true),
              deed: { n: None, m: Some(FirstOf), edit: false, move_: 1, },
              new_: Some({
                on: Some(Of(Either(MineIs(3)))),
                n: None,
                leads: ToHost,
              }),
              place: Some(2),
            },
          ],
          after: Some((Lesser(ByN(true)), Another)),
          turn: ByShelf,
          books: [
            (1, 1, 0, 0, "h", None),
            (1, 2, 1, 2, "h", None),
            (2, 3, 4, 0, "p", Some(0)),
            (1, 4, 4, 1, "p", None),
          ],
          most: [3, 2],
          by: 2,
          edit: Some(2),
          few: true,
        },
        books: [
          (1, 1, 0, 0, "h", None),
          (1, 2, 1, 2, "h", None),
          (2, 3, 4, 0, "p", Some(0)),
          (1, 4, 4, 1, "p", None),
        ],
        most: [3, 2],
      },
    ],
  ),
  (
    "two have one number, and a rule stops before that is refused",
    [
      {
        case: {
          ones: [
            {
              finds: Sure(Of(One), Nr(20), Is_(0)),
              asks: Any_,
              deed: { n: Some(Is_(0)), m: None, edit: false, move_: 1, },
              new_: Some({ on: Some(Here), n: None, leads: ToHost, }),
              place: Some(0),
            },
            {
              finds: All_(Of(One), ByNumber(false), None, false, false),
              asks: NIs(3),
              deed: { n: Some(MostOfHere), m: None, edit: false, move_: 3, },
              new_: None,
              place: Some(1),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 3, 0, "p", None),
            (2, 2, 3, 2, "h", None),
            (1, 3, 0, 2, "p", Some(1)),
          ],
          most: [1, 3],
          by: 3,
          edit: None,
          few: true,
        },
        books: [
          (1, 1, 3, 0, "p", None),
          (2, 2, 3, 2, "h", None),
          (1, 3, 0, 2, "p", Some(1)),
        ],
        most: [1, 3],
      },
    ],
  ),
  (
    "whether a new one is in a set of another hangs on what is done to it at once",
    [
      {
        case: {
          ones: [
            {
              finds: Sure(Of(Either(ByIs(2))), Nr(20), Is_(3)),
              asks: Any_,
              deed: { n: Some(MostOf), m: None, edit: false, move_: 0, },
              new_: Some({ on: Some(Here), n: Some(LastOf), leads: ToHost, }),
              place: None,
            },
            {
              finds: All_(
                Of(Either(ByIs(2))),
                ByNumber(false),
                None,
                false,
                true,
              ),
              asks: NIs(1),
              deed: { n: Some(ByIt), m: Some(NOfOne), edit: false, move_: 2, },
              new_: None,
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (2, 1, 3, 2, "p", None),
            (1, 2, 1, 1, "p", None),
            (1, 3, 1, 1, "p", None),
            (1, 4, 1, 1, "p", Some(2)),
          ],
          most: [5, 0],
          by: 3,
          edit: Some(2),
          few: true,
        },
        books: [
          (2, 1, 1, 1, "p", None),
          (1, 2, 4, 1, "p", None),
          (1, 3, 3, 1, "p", None),
          (1, 4, 0, 0, "p", Some(2)),
        ],
        most: [3, 3],
      },
    ],
  ),
  (
    "what stands in a column that may be changed tells nothing of whether two meet",
    [
      {
        case: {
          ones: [
            {
              finds: Sure(Of(Either(ByIs(2))), Nr(3), MostOfHere),
              asks: NIs(1),
              deed: { n: Some(LastOf), m: Some(LimOf), edit: true, move_: 1, },
              new_: Some({
                on: Some(Of(Either(OneHas(1)))),
                n: Some(FirstOf),
                leads: ToFirst,
              }),
              place: None,
            },
            {
              finds: The(Two, true),
              asks: Any_,
              deed: { n: Some(ByIt), m: None, edit: false, move_: 0, },
              new_: Some({
                on: Some(Of(Either(MostIs(2)))),
                n: Some(If_(MostIs(1))),
                leads: Nowhere,
              }),
              place: Some(1),
            },
          ],
          after: None,
          turn: ByShelf,
          books: [(1, 1, 4, 0, "p", None), (2, 2, 4, 1, "p", None)],
          most: [3, 2],
          by: 3,
          edit: None,
          few: false,
        },
        books: [(1, 1, 4, 0, "p", None), (2, 2, 4, 1, "p", None)],
        most: [3, 2],
      },
      {
        case: {
          ones: [
            {
              finds: Sure(Of(Either(OneHas(4))), Nr(7), KOf),
              asks: KUnder,
              deed: { n: Some(ByIt), m: None, edit: false, move_: 0, },
              new_: None,
              place: None,
            },
            {
              finds: Sure(Of(Two), AsOne, MostOfHere),
              asks: NIs(2),
              deed: { n: Some(SumOf), m: Some(LastOf), edit: false, move_: 1, },
              new_: Some({ on: None, n: Some(FirstOf), leads: Nowhere, }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [(2, 1, 3, 1, "h", None), (2, 2, 2, 0, "p", Some(0))],
          most: [5, 0],
          by: 4,
          edit: Some(3),
          few: false,
        },
        books: [(2, 1, 3, 1, "h", None), (2, 2, 2, 0, "p", Some(0))],
        most: [5, 0],
      },
    ],
  ),
  (
    "with other numbers a rule speaks of another shelf, whatever keeps it from doing anything there",
    [
      {
        case: {
          ones: [
            {
              finds: All_(Of(Two), ByN(false), None, false, false),
              asks: HeldIs(2),
              deed: { n: Some(OtherOne), m: None, edit: false, move_: 1, },
              new_: None,
              place: None,
            },
            {
              finds: Shelf_(Of(Either(OneHas(2))), NOfOne),
              asks: HeldIs(0),
              deed: { n: None, m: Some(SumOf), edit: false, move_: 0, },
              new_: None,
              place: None,
            },
            {
              finds: All_(Of(One), ByN(false), Some(1), false, false),
              asks: Told(OneHas(3)),
              deed: { n: None, m: None, edit: true, move_: 1, },
              new_: Some({
                on: Some(Of(Either(MostIs(2)))),
                n: Some(KOf),
                leads: Nowhere,
              }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [(1, 1, 4, 1, "p", None), (2, 2, 2, 1, "p", None)],
          most: [1, 1],
          by: 3,
          edit: None,
          few: false,
        },
        books: [(1, 1, 4, 0, "p", None), (2, 2, 1, 0, "p", None)],
        most: [5, 3],
      },
      {
        case: {
          ones: [
            {
              finds: The(One, false),
              asks: Any_,
              deed: { n: Some(Is_(3)), m: None, edit: true, move_: 1, },
              new_: Some({
                on: Some(Of(Either(MostIs(2)))),
                n: Some(NOfOne),
                leads: Nowhere,
              }),
              place: None,
            },
            {
              finds: All_(Of(Two), AnyOrder, None, false, false),
              asks: Open_(Of(Either(ByIs(1))), 2),
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: Some({
                on: Some(Of(Either(MineIs(4)))),
                n: Some(Is_(3)),
                leads: Nowhere,
              }),
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [
            (1, 1, 4, 1, "h", None),
            (2, 2, 4, 1, "p", None),
            (2, 3, 1, 1, "p", None),
            (1, 4, 2, 0, "h", Some(0)),
          ],
          most: [1, 2],
          by: 1,
          edit: Some(2),
          few: false,
        },
        books: [
          (1, 1, 1, 1, "h", None),
          (2, 2, 3, 1, "p", None),
          (2, 3, 4, 2, "p", None),
          (1, 4, 4, 1, "h", Some(0)),
        ],
        most: [5, 5],
      },
    ],
  ),
  (
    "what several add to a new one is put together in the order that is said, and not as they are listed",
    [
      {
        case: {
          ones: [
            {
              finds: Sure(Here, Nr(7), Is_(1)),
              asks: Any_,
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(1),
            },
            {
              finds: Sure(Here, Nr(7), NOfOne),
              asks: Any_,
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: Some(0),
            },
            {
              finds: The(One, false),
              asks: Any_,
              deed: { n: Some(Add_(1)), m: None, edit: false, move_: 0, },
              new_: None,
              place: None,
            },
          ],
          after: None,
          turn: ByShelf,
          books: [(1, 1, 3, 0, "p", None), (2, 2, 0, 0, "p", None)],
          most: [3, 3],
          by: 1,
          edit: None,
          few: false,
        },
        books: [(1, 1, 2, 0, "p", None), (2, 2, 0, 0, "p", None)],
        most: [3, 3],
      },
    ],
  ),
]

///|
/// Which one it is, and what is wrong with it, without the rules.
fn heads_of(what : String) -> String {
  let lines = what.split("\n").map(x => x.to_owned()).to_array()
  let from = lines.search_by(x => x == "}").unwrap_or(0) + 1
  "\{lines[0]} \{lines[from:].to_owned().join(" ")}"
}

///|
/// Runs those that were found by one of these, and tells which of them are wrong. Each is done as it was found; with
/// `AXIOM_KEPT_COPIES=1` for many at once as well (`Case::by_engine`), which takes some twenty times as long. Those
/// that are made out of one another are left out of that: with two at once there are too many ways to foretell.
async fn run_kept(which : (String) -> Bool) -> Unit {
  let tries = Tries::new("kept")
  let copies = @env.get_env_var("AXIOM_KEPT_COPIES") is Some(_)
  let mut copied = 0
  for one in kept {
    let (name, all) = one
    guard which(name) else { continue }
    let many = copies && name != told_to_an_end
    if many {
      copied += all.length()
    }
    for i, one in all {
      let { case, books, most, } = one
      let places = case.ones.filter_map(one => one.place)
      let said = if places.length() == case.ones.length() { 0 } else { 1 }
      case.goes_through(
        tries,
        "\{name}, \{i + 1}",
        said,
        _ => Some({ ..case, books, most, }),
        many~,
      )
    }
  }
  if copies {
    println("kept, for many at once as well = \{copied}")
  }
  guard tries.wrong is [] else {
    fail(
      "\{tries.wrong.length()} are wrong\n\{tries.wrong.map(x => heads_of(x)).join("\n")}\n\{tries.wrong[0]}",
    )
  }
}

///|
let held_first = "whatever can be told is held before anything is done"

///|
let told_to_an_end = "one is made out of another, and that out of a third"

///|
async test "what has once been found wrong is right" {
  run_kept(name => name != held_first && name != told_to_an_end)
}

///|
async test "rows of which it can be told are held first, whatever cannot be told beside them" {
  run_kept(name => name == held_first)
}

///|
async test "to foretell what is made out of new rows comes to an end" {
  run_kept(name => name == told_to_an_end)
}

///|
/// The n-th of those that were found by this.
fn kept_as(name : String, n : Int32) -> Kept raise {
  guard kept.iter().find_first(one => one.0 == name) is Some((_, all)) else {
    fail("none is kept as \{name}")
  }
  all[n]
}

///|
/// What is worked out by hand has been wrong as well. Where it was put right it could have been made too lenient:
/// so each of these is held against an engine that would be wrong there, and that has to be told.
test "what is worked out by hand still tells where the engine is wrong" {
  // Whether an engine that comes to this, going by what was there, is told to be wrong.
  let told = (case : Case, got : String) => {
    let tries = Tries::new("by hand")
    ignore(
      tries.compare(
        (got, true),
        case.by_hand(false),
        said=false,
        together=case.together(false, false),
        asks=case.asks(false),
        "",
      ),
    )
    tries.wrong.length() > 0
  }
  // The rows of a set in no order: an engine that lets a later one find what an earlier one has done.
  let { case, .. } = kept_as(
    "the rows of a set in no order find nothing of each other", 0,
  )
  assert_eq(case.together(false, false), [
    "2 1 103 1 d, 2 2 3 1 d, 2 3 3 1 d, 2 4 3 1 d | 4, 405",
  ])
  for one in case.together(false, false) {
    assert_false(told(case, one))
  }
  assert_eq(case.by_hand(false).length(), 2)
  for one in case.by_hand(false) {
    assert_true(told(case, one))
  }
  // Two that make sure of one book, listed the other way round than is said: it is born with what the first gives.
  let { case, .. } = kept_as(
    "what several add to a new one is put together in the order that is said, and not as they are listed",
    0,
  )
  assert_eq(case.together(false, false), [
    "1 1 4 0 p, 1 7 5 0 p, 2 2 0 0 p | 1000003, 3",
  ])
  assert_true(told(case, "1 1 4 0 p, 1 7 6 0 p, 2 2 0 0 p | 1000003, 3"))
  assert_true(told(case, "1 1 4 0 p, 1 7 3 0 p, 2 2 0 0 p | 1000003, 3"))
  // Which shelf a rule speaks of is told also where it is refused before it comes to that, or finds nothing.
  for i in 0..<2 {
    let { case, books, most, } = kept_as(
      "with other numbers a rule speaks of another shelf, whatever keeps it from doing anything there",
      i,
    )
    let other : Case = { ..case, books, most, }
    assert_true(case.speaks_of(i == 0) != other.speaks_of(i == 0))
    // What the conditions come to is no part of it.
    let same = case.books.copy()
    same[1] = {
      let b = same[1]
      (b.0, b.1, b.2 + 100L, b.3 + 100L, b.4, b.5)
    }
    assert_eq(
      { ..case, books: same, }.speaks_of(i == 0),
      case.speaks_of(i == 0),
    )
  }
  // A total that one of them reads: it is read where it is what is written, and not where the payload is.
  let both_add = "both add to a total that one of them reads"
  for i in 0..<3 {
    let { case, .. } = kept_as(
      "what the payload says is written goes by no total", i,
    )
    assert_eq(case.asks(false), [])
    let ones = case.ones.map(one => {
      ..one,
      deed: { ..one.deed, edit: false, },
    })
    assert_eq({ ..case, ones, }.asks(false), [both_add])
  }
  // It is read as well for one that the rule makes itself, as soon as the condition may hold for it: by what it
  // is given, or because others may change that. And nothing is known of one that is there already.
  let { case, .. } = kept_as(
    "a new one to which nothing is done is asked for no total", 0,
  )
  assert_eq(case.asks(false), [])
  let first = case.books.copy()
  first[0] = (1, 1L, 4L, 2L, "p", None)
  let there = case.books.copy()
  there[3] = (1, 4L, 1L, 0L, "p", None)
  for
    one in [
      (Finds::Sure(Here, Nr(2L), Is_(1L)), case.books),
      (Sure(Here, Nr(2L), NOfOne), first),
      (Sure(Here, Nr(4), Is_(2)), there),
    ] {
    let ones = case.ones.copy()
    ones[1] = {
      ..ones[1],
      finds: one.0,
      deed: { ..ones[1].deed, n: Some(Is_(7L)), },
    }
    assert_eq(
      { ..case, ones, books: one.1, }.asks(false),
      [both_add],
      msg="\{@debug.to_string(one)}",
    )
  }
  // A new row that falls into the set of another, while a third is before one of the two.
  let { case, books, most, } = kept_as(
    "one of two finds nothing of what is only before the other", 0,
  )
  for case in [case, { ..case, books, most, }] {
    assert_eq(case.asks(false), [])
    let ones = case.ones.copy()
    ones[0] = { ..ones[0], finds: Shelf_(Of(Two), ByIt), }
    assert_eq({ ..case, ones, }.asks(false), [
      "one makes a row that falls into the set of another",
    ])
  }
  // With other numbers it is the same only if the same is born as well.
  let { case, books, most, } = kept_as(
    "whether a new one is in a set of another hangs on what it is born with", 0,
  )
  let other : Case = { ..case, books, most, }
  assert_true(case.each_alone(false) != other.each_alone(false))
  let same = case.books.copy()
  same[0] = {
    let b = same[0]
    (b.0, b.1, b.2, b.3 + 1L, b.4, b.5)
  }
  assert_eq({ ..case, books: same, }.each_alone(false), case.each_alone(false))
  // And only if the same is written into it by the rule that makes it: here that is what its shelf has.
  let { case, books, most, } = kept_as(
    "whether a new one is in a set of another hangs on what is done to it at once",
    0,
  )
  let other : Case = { ..case, books, most, }
  assert_true(case.each_alone(false) != other.each_alone(false))
  assert_eq(case.asks(false).is_empty(), !other.asks(false).is_empty())
  let same = case.books.copy()
  same[1] = {
    let b = same[1]
    (b.0, b.1, b.2, b.3 + 1L, b.4, b.5)
  }
  assert_eq({ ..case, books: same, }.each_alone(false), case.each_alone(false))
  // One that is removed is asked for nothing, and no other is made of it. One that stays is.
  let { case, .. } = kept_as(
    "one that is removed is not written, and no other is made of it", 0,
  )
  assert_eq(case.asks(false), [])
  let ones = case.ones.copy()
  ones[2] = {
    ..ones[2],
    deed: { ..ones[2].deed, n: Some(Is_(1L)), move_: 0, },
  }
  assert_eq({ ..case, ones, }.asks(false), [both_add])
  // Two with one number: that is refused in the end, and what stops a rule before that is told instead.
  let { case, .. } = kept_as(
    "two have one number, and a rule stops before that is refused", 0,
  )
  assert_eq(case.by_hand(false), ["made and removed"])
  assert_eq({ ..case, ones: [case.ones[0]], }.by_hand(false), ["refused"])
}
