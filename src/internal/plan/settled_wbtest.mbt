///|
test "what an expression comes to when only one of its columns is known" {
  let column = (name : String) => {
    Ast::Mine({ from: "A", hops: [], column: name, ty: Int, })
  }
  let known = column("known")
  let none = column("none")
  let open = column("open")
  let settled = (x : Ast) => {
    x.settled(y => {
      if y == known {
        Some(Int(3L))
      } else if y == none {
        Some(NoValue)
      } else {
        None
      }
    })
  }
  let yes : Ast = Lit(Bool(true))
  let no : Ast = Lit(Bool(false))
  let int = (n : Int64) => Ast::Lit(Int(n))
  let ask = (op : Op, parts : Array[Ast]) => settled(Apply(op, parts))
  let t = Some(Lit::Bool(true))
  let f = Some(Lit::Bool(false))
  for
    i, c in [
      // both sides, and one side that settles it
      (ask(And, [yes, yes]), t),
      (ask(And, [open, no]), f),
      (ask(And, [no, open]), f),
      (ask(And, [open, yes]), None),
      (ask(Or, [no, no]), f),
      (ask(Or, [open, yes]), t),
      (ask(Or, [open, no]), None),
      (ask(Not, [yes]), f),
      (ask(Not, [no]), t),
      (ask(Not, [open]), None),
      // the same on both sides is the same whatever it is
      (ask(Equal, [open, open]), t),
      (ask(Equal, [known, int(3L)]), t),
      (ask(Equal, [known, int(4L)]), f),
      (ask(Equal, [known, open]), None),
      (ask(Equal, [Lit(Decimal(10L, 1)), Lit(Decimal(100L, 2))]), None),
      (ask(In, [known, open, int(3L)]), t),
      (ask(In, [known, open, int(4L)]), None),
      (ask(In, [known, int(5L), int(4L)]), f),
      (ask(In, [open, int(5L)]), None),
      (ask(Less, [open, open]), f),
      (ask(Less, [known, int(4L)]), t),
      (ask(Less, [known, int(3L)]), f),
      (ask(Less, [Lit(Span(1L)), Lit(Span(2L))]), t),
      (ask(Less, [known, open]), None),
      (ask(Less, [Lit(Forever), Lit(Forever)]), f),
      (ask(AtMost, [open, open]), t),
      (ask(AtMost, [known, int(3L)]), t),
      (ask(AtMost, [known, int(2L)]), f),
      (ask(AtMost, [Lit(Span(3L)), Lit(Span(2L))]), f),
      (ask(IsNone, [none]), t),
      (ask(IsNone, [known]), f),
      (ask(IsNone, [open]), None),
      // a value that is not there
      (ask(There, [known]), Some(Int(3L))),
      (ask(There, [none]), None),
      (ask(Known(true), [none, no]), t),
      (ask(Known(false), [none, yes]), f),
      (ask(Known(false), [known, yes]), t),
      (ask(Known(true), [open, yes]), t),
      (ask(Known(true), [open, no]), None),
      (ask(UnlessErased(true), [open, yes]), t),
      (ask(UnlessErased(true), [open, no]), None),
      (ask(UnlessErased(true), [known, no]), None),
      (ask(OrElse, [none, int(1L)]), Some(Int(1L))),
      (ask(OrElse, [known, int(1L)]), Some(Int(3L))),
      (ask(OrElse, [open, int(1L)]), None),
      (ask(If, [yes, known, open]), Some(Int(3L))),
      (ask(If, [no, open, known]), Some(Int(3L))),
      (ask(If, [yes, open, known]), None),
      (ask(If, [open, known, int(3L)]), Some(Int(3L))),
      (ask(If, [open, known, int(4L)]), None),
      (ask(Add, [int(1L), int(1L)]), None),
      (settled(Now), None),
      // a condition about another row: its columns are not those that are known here
      (
        settled(Held({ name: "n", of: "B", on: Line, at: [], body: known, })),
        None,
      ),
      (settled(Held({ name: "n", of: "B", on: Line, at: [], body: yes, })), t),
    ] {
    if c.0 != c.1 {
      fail("case \{i} came to another answer")
    }
  }
}
