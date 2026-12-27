// A value is read, taken along, and put back into the cell it was read from; somebody has changed that in between.
// To say who is first, or that a rule goes by what was there, is no help: both are said, and the change is lost.

///|
fn r(
  put? : Put,
  also? : Put,
  slip? : Val,
  place? : Int32,
  as_read~ : Array[Int32] = [],
  over~ : Array[Int32] = [],
) -> R {
  { if_: Always, put, also, slip, place, as_read, over, }
}

///|
fn rules(
  start~ : Array[R] = [],
  first : Array[R],
  then : Array[R],
  one~ : Bool = true,
  reads~ : Bool = false,
) -> Set {
  { start, first, then, one, reads, }
}

///|
fn data(rows : Array[(Int32, Int64)]) -> Data {
  {
    purses: [(10L, 20L), (0L, 0L)],
    slips: [0L, 0L],
    rows,
    by: 1L,
    limit: 0L,
    minute: 0L,
  }
}

///|
/// A rule by its layer and its place in it, and the column.
fn those(all : Array[(Int32, Int32, Int32)]) -> String {
  all
  .map(x => {
    "\{["ask", "spent", "slip"][x.0]}#\{x.1 + 1} \{["a", "b", "slips"][x.2]}"
  })
  .join(", ")
}

///|
/// What is asked of two rules of one layer: who is first, or that the one goes by what was there.
fn Plain::of_a_layer(self : Plain) -> String {
  let order = self.meets.map(x => "\{["ask", "spent", "slip"][x]}: who is first")
  let old = if self.old is [] { [] } else { ["old: \{those(self.old)}"] }
  [..order, ..old].join("; ")
}

///|
priv struct Case_ {
  name : String
  set : Set
  rows : Array[(Int32, Int64)]
  /// What is asked of two of one layer once this much is said; what the engine comes to; which changes are lost by
  /// which rule; and where it has to be said that something is put over them.
  asks : String
  end : String
  loses : String
  back : String
}

///|
/// 10 are there; 3 are spent, and there is a fee of 1.
fn cases() -> Array[Case_] {
  let left = r(slip=Less(0, 3L))
  let fee = r(put=Adds(0, K(-1L)))
  let puts = r(put=Sets(0, Given))
  [
    {
      name: "nothing is said",
      set: rules([left, fee], [puts]),
      rows: [(0, 3L)],
      asks: "old: spent#1 a",
      end: "7,20 0,0 | 0:7",
      loses: "slip#1 a",
      back: "slip#1 a",
    },
    {
      name: "the one that reads goes by what was there",
      set: rules([{ ..left, as_read: [0], }, fee], [puts]),
      rows: [(0, 3L)],
      asks: "old: spent#1 a",
      end: "7,20 0,0 | 0:7",
      loses: "slip#1 a",
      back: "slip#1 a",
    },
    {
      name: "the one that reads is first",
      set: rules([{ ..left, place: Some(0), }, { ..fee, place: Some(1), }], [
        puts,
      ]),
      rows: [(0, 3L)],
      asks: "",
      end: "7,20 0,0 | 0:7",
      loses: "slip#1 a",
      back: "slip#1 a",
    },
    {
      // Nothing is lost here; it is asked all the same, since no order is looked at.
      name: "the one that reads is second",
      set: rules([{ ..left, place: Some(1), }, { ..fee, place: Some(0), }], [
        puts,
      ]),
      rows: [(0, 3L)],
      asks: "",
      end: "6,20 0,0 | 0:6",
      loses: "",
      back: "slip#1 a",
    },
    {
      name: "the change is in the layer in which it is put back, and before that",
      set: rules([left], [
        { ..fee, place: Some(0), },
        { ..puts, place: Some(1), },
      ]),
      rows: [(0, 3L)],
      asks: "",
      end: "7,20 0,0 | 0:7",
      loses: "slip#2 a",
      back: "slip#2 a",
    },
    {
      name: "the change is in a layer of its own",
      set: rules(start=[r(put=Adds(0, Given))], [puts], [], reads=true),
      rows: [(0, 3L)],
      asks: "",
      end: "7,20 0,0 | ",
      loses: "spent#1 a",
      back: "spent#1 a",
    },
    {
      name: "all in one layer, by way of the other number",
      set: rules(
        [
          r(put=Sets(1, Col(0)), place=0),
          { ..fee, place: Some(1), },
          r(put=Sets(0, Col(1)), place=2),
        ],
        [],
      ),
      rows: [(0, 3L)],
      asks: "",
      end: "10,10 0,0 | ",
      loses: "spent#3 a",
      back: "spent#3 a",
    },
    {
      // Two are spent. There is no other rule that could be named.
      name: "what one turn of a rule has read another turn of it puts back",
      set: rules(
        [r(put=Sets(0, Col(1)), also=Sets(1, Twice(0)), place=0)],
        [],
        one=false,
      ),
      rows: [(0, 3L), (0, 1L)],
      asks: "",
      end: "20,40 0,0 | ",
      loses: "spent#1 a, spent#1 b",
      back: "spent#1 a, spent#1 b",
    },
    {
      name: "it is added to and then set to nothing",
      set: rules([r(put=Adds(0, K(5L))), left], [r(put=Sets(0, K(0L)))]),
      rows: [(0, 3L)],
      asks: "old: spent#2 a",
      end: "0,20 0,0 | 0:7",
      loses: "",
      back: "",
    },
    {
      // It is added to the other number only after both are read.
      name: "what is put into the other number at the same time has not been read before",
      set: rules([r(put=Adds(0, K(5L)), slip=Col(0))], [
        r(put=Sets(0, Twice(1)), also=Adds(1, Col(0))),
      ]),
      rows: [(0, 3L)],
      asks: "",
      end: "40,35 0,0 | 0:10",
      loses: "",
      back: "",
    },
    {
      name: "the decision has said what is left, and nobody else changes it",
      set: rules([puts], [], reads=true),
      rows: [(0, 3L)],
      asks: "",
      end: "7,20 0,0 | ",
      loses: "",
      back: "",
    },
    {
      name: "it is taken away and not put back",
      set: rules([r(put=Adds(0, K(-3L))), fee, r(slip=K(3L))], []),
      rows: [(0, 3L)],
      asks: "spent: who is first",
      end: "6,20 0,0 | 0:3",
      loses: "",
      back: "",
    },
  ]
}

///|
async test "a value that is put back over a change made in between" {
  let wrong = []
  for one in cases() {
    let d = data(one.rows)
    let plain = one.set.plain()
    let (end, lost) = by_hand(one.set, d, one.set.ids(d)[0])
    // Where it is not said who is first the dispatch stops, and what it would come to is told by hand alone.
    let does = does(one.set, [d], unsaid=true)[0]
    let does = if one.set.says_too_little() && does.has_prefix("STOPPED") {
      one.end
    } else {
      does
    }
    let got = (
      plain.of_a_layer(),
      does,
      those(lost.map(l => (l.part, l.rule, l.column))),
      those(plain.carried),
    )
    if got != (one.asks, one.end, one.loses, one.back) ||
      end != Some(got.1) ||
      one.set.told_back() != one.back {
      wrong.push(
        "\{one.name}\n  \{@debug.to_string(got)}\n  by hand \{@debug.to_string(end)}\n  the check \{one.set.told_back()}",
      )
    }
  }
  assert_true(wrong is [], msg=wrong.join("\n"))
}
