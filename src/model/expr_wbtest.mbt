///|
priv struct Seat {
  row : Field[Seat, Int64, Fixed]
  due : Field[Seat, Time?, Mutable]
  up : Field[Seat, Id[Seat], Link]
  open : Field[Seat, Bool, Mutable]
}

///|
let seat_name : Name[Seat] = name("Seat")

///|
let seat : Entity[Seat] = entity(seat_name, c => {
  row: c.col("row", int),
  due: c.mutable("due", opt(time)),
  up: c.refers("up_id", seat_name),
  open: c.mutable("open", bool),
})

///|
let host : Host[Seat, Plain] = { unit: (), }

///|
let line : Line[Seat, Reader] = { unit: (), }

///|
let row : @plan.Ast = Cell(Host, {
  from: "Seat",
  hops: [],
  column: "row",
  ty: Int,
})

///|
test "a division keeps how it is rounded and what a division by zero gives" {
  let x = host[seat.f.row].over(lit(3L), round=HalfEven, if_zero=lit(9L))
  assert_eq(x.ast, Apply(Over(HalfEven), [row, Lit(Int(3L)), Lit(Int(9L))]))
}

///|
test "more and at least are less and at most the other way round" {
  let seven : Expr[Seat, Plain, Int64] = lit(7L)
  assert_eq(host[seat.f.row].more(seven).ast, seven.less(host[seat.f.row]).ast)
  assert_eq(
    host[seat.f.row].at_least(seven).ast,
    seven.at_most(host[seat.f.row]).ast,
  )
}

///|
test "a condition on an optional value says what counts without one" {
  let due : @plan.Ast = Cell(Host, {
    from: "Seat",
    hops: [],
    column: "due",
    ty: Opt(Time),
  })
  assert_eq(
    host[seat.f.due].known(t => t.less(host.now()), if_none=true).ast,
    Apply(Known(true), [due, Apply(Less, [Apply(There, [due]), Now])]),
  )
}

///|
test "a condition with a name knows the row it is said of" {
  let open = condition("open", of=seat, s => s[seat.f.open])
  let up : @plan.Hop = { via: "up_id", to: "Seat", maybe: false, now: false, }
  let held = (x : Expr[Seat, _, Bool]) => {
    guard x.ast is Held(h) else { abort("no condition") }
    (h.name, h.of, h.on, h.at)
  }
  assert_eq(held(host.holds(open)), ("open", "Seat", Host, []))
  assert_eq(held(host.holds_at(seat.f.up, open)), ("open", "Seat", Host, [up]))
  assert_eq(
    held(
      {
        let asked = line.holds_at(seat.f.up.then(seat.f.up), open)
        { ast: asked.ast, }
      },
    ),
    ("open", "Seat", Line, [up, up]),
  )
}

///|
test "every part of an expression is visited, conditions with a name too" {
  let open = condition("open", of=seat, s => s[seat.f.open])
  let seen : Array[String] = []
  (host.holds(open) & host[seat.f.row].less(lit(3L))).ast.walk(x => {
    if x is Cell(_, path) {
      seen.push(path.text())
    }
  })
  assert_eq(seen, ["open", "row"])
}

///|
test "a column keeps where it was declared, a walk every step of the way" {
  let path = seat.f.up.then(seat.f.up.then(seat.f.row)).path()
  assert_eq(path.text(), "up_id.up_id.row")
  assert_eq(seat.plan.column("due").map(c => c.how), Some(Mutable))
}
