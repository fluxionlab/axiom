///|
fn beyond(f : () -> Unit raise) -> Bool {
  try f() catch {
    @code.Misused(_) => true
    _ => false
  } noraise {
    _ => false
  }
}

///|
test "decimals are aligned, and none is cut down" {
  let a = units(150, scale=2)
  let b = units(5, scale=1)
  assert_eq(a.plus(b).units(), 200)
  assert_eq(b.minus(a).units(), -100)
  assert_eq(a.plus(b).scale(), 2)
  assert_true(units(15, scale=1) == a)
  assert_true(b < a && units(-1, scale=0) < units(-9, scale=1))
  assert_eq(a.times(-3).units(), -450)
  let top = units(@int64.MAX_VALUE, scale=0)
  assert_true(beyond(() => ignore(top.times(2))))
  assert_true(beyond(() => ignore(top.plus(units(1, scale=0)))))
  assert_true(beyond(() => ignore(top.plus(units(1, scale=1)))))
  assert_true(
    beyond(() => ignore(units(@int64.MIN_VALUE, scale=0).over(-1, round=Down))),
  )
  assert_true(beyond(() => ignore(a.over(0, round=Down))))
  // Two that no `Double` can tell apart.
  assert_true(
    units(9007199254740992, scale=0) < units(9007199254740993, scale=0),
  )
  assert_eq(units(9007199254740993, scale=0).times(1).units(), 9007199254740993)
}

///|
test "what does not come out even goes the way that is said" {
  let of = (n : Int64, by : Int64) => {
    let d = units(n, scale=0)
    [Round::Down, Up, HalfEven].map(round => d.over(by, round~).units())
  }
  assert_eq(of(7, 2), [3, 4, 4])
  assert_eq(of(5, 2), [2, 3, 2])
  assert_eq(of(-7, 2), [-4, -3, -4])
  assert_eq(of(-5, 2), [-3, -2, -2])
  assert_eq(of(5, -2), [-3, -2, -2])
  assert_eq(of(-5, -2), [2, 3, 2])
  assert_eq(of(-4, 3), [-2, -1, -1])
  assert_eq(of(6, 3), [2, 2, 2])
}

///|
test "forever stays, and moments are not cut down" {
  let forever = at_ms(@int64.MAX_VALUE)
  assert_eq(at_ms(5).plus(seconds(1)).ms(), 1005)
  assert_true(forever.plus(seconds(-1)) == forever)
  assert_true(at_ms(@int64.MAX_VALUE - 1).plus(seconds(1)) == forever)
  assert_eq(at_ms(5).since(at_ms(1005)).ms(), -1000)
  assert_true(beyond(() => ignore(forever.since(at_ms(-1)))))
}
