// A row that may come about in several ways is told once, with all of them. Two are told of only where more is not the
// same than the way.

///|
/// The row with the key 1, made by `by` and born with this number.
fn one_of(n : Int64, by : String, ways : Array[Array[Int32]]) -> Coming {
  let cells : Map[String, Holding] = { "n": written(Int(n)) }
  {
    piece: 9,
    said: true,
    row: { entity: "Box", id: "1", },
    cells,
    left: [cells],
    keys: [Key("Box", 0, "1")],
    ways,
    by,
  }
}

///|
/// What is told of the rows that come: with which number, by what, and in which ways.
fn told(may : May) -> Array[String] {
  may.came.map(one => {
    let n = match one.cells.get("n") {
      Some({ value: Int(n), .. }) => "\{n}"
      _ => "?"
    }
    let ways = one.ways.map(way => way.map(i => "\{i}").join(" then "))
    "\{n} by \{one.by}: \{ways.join(", or ")}"
  })
}

///|
test "a row that is the same whichever way it has come about is told once" {
  let may = May::new()
  may.comes(one_of(5L, "a", [[1, 9], [2, 9]]))
  // The first of these is known already.
  may.comes(one_of(5L, "a", [[2, 9], [3, 9]]))
  assert_eq(told(may), ["5 by a: 1 then 9, or 2 then 9, or 3 then 9"])
  assert_eq(may.births(), 3)
}

///|
test "a row that may be born with one thing or with another is told as two" {
  let may = May::new()
  may.comes(one_of(5L, "a", [[1, 9], [2, 9]]))
  // In the same way as before, and in another.
  may.comes(one_of(6L, "a", [[2, 9], [3, 9]]))
  assert_eq(told(may), [
    "5 by a: 1 then 9, or 2 then 9", "6 by a: 2 then 9, or 3 then 9",
  ])
  assert_eq(may.births(), 4)
}

///|
test "a row that is left as one thing or as another is told as two" {
  let may = May::new()
  may.comes(one_of(5L, "a", [[1, 9]]))
  may.comes({ ..one_of(5L, "a", [[2, 9]]), left: [{ "n": written(Int(7)) }], })
  assert_eq(told(may), ["5 by a: 1 then 9", "5 by a: 2 then 9"])
}

///|
/// A row made out of one that is there is not among those that come about in too many ways, though all else is the same.
test "a row made out of a new one and one that is not are told as two" {
  let may = May::new()
  may.comes(one_of(5L, "a", [[9]]))
  may.comes(one_of(5L, "a", [[1, 9], [2, 9], [3, 9]]))
  assert_eq(told(may), [
    "5 by a: 9", "5 by a: 1 then 9, or 2 then 9, or 3 then 9",
  ])
  let crowds : Crowds = Map([])
  assert_false(may.crowded(crowds, 3))
  assert_true(may.crowded(crowds, 2))
  assert_eq(crowds.keys().collect(), ["a"])
}

///|
test "what those have in common that come about in too many ways" {
  let may = May::new()
  may.comes(one_of(5L, "a", [[1, 9], [2, 9]]))
  may.comes(one_of(6L, "a", [[1, 9], [3, 9]]))
  let crowds : Crowds = Map([])
  assert_true(may.crowded(crowds, 2))
  // They are born with one number or with the other: so none is known.
  assert_eq(crowds.get("a").map(cells => cells.length()), Some(0))
}
