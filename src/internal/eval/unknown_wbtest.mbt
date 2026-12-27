// What does not go together, or belongs to a read alone, is an error. It is never a condition that
// does not hold.

///|
/// One value of each kind, as columns have them.
let of_each_kind : Array[(String, @plan.Ast)] = [
  ("none", Lit(NoValue)),
  ("text", Lit(Text("a"))),
  ("number", Lit(Int(1L))),
  ("yes or no", Lit(Bool(true))),
  ("erased", Cell(Host, path("gone", Personal(Text(0, 9), on_record=false)))),
  ("record", Cell(Host, path("edit", Edit(Int)))),
]

///|
test "two values that do not go together are not compared" {
  let fits = (op : @plan.Op, kind : String) => {
    match op {
      Equal | In => ["text", "number", "yes or no"].contains(kind)
      Contains => kind == "text"
      _ => kind == "number"
    }
  }
  let out = []
  for
    op in [
      @plan.Op::Equal,
      In,
      Less,
      AtMost,
      Contains,
      Add,
      Sub,
      Times,
      Later,
      Since,
    ] {
    for a in of_each_kind {
      for b in of_each_kind {
        let right = a.0 == b.0 && fits(op, a.0)
        if wrong(Apply(op, [a.1, b.1])) == right {
          out.push("\{@debug.to_string(op)} of \{a.0} and \{b.0}")
        }
      }
    }
  }
  assert_eq(out, [])
}

///|
test "what only a read can say is an error in memory" {
  let yes : @plan.Ast = Lit(Bool(true))
  for
    x in [
      @plan.Ast::Arg("a", Bool),
      IfGiven("a", yes),
      Beside({
        asked: There,
        entity: "Order",
        used: None,
        number: 0,
        under: None,
        at: None,
        where_: yes,
      }),
      Apply(OrHidden, [yes, yes]),
    ] {
    for
      said in [
        x,
        Apply(Not, [x]),
        Apply(And, [yes, x]),
        Apply(Or, [Lit(Bool(false)), x]),
        Apply(If, [x, yes, yes]),
        Apply(Known(false), [yes, x]),
        Apply(IsNone, [x]),
      ] {
      assert_true(wrong(said))
    }
  }
}

///|
test "an operation with too few or too many parts is an error" {
  let one : @plan.Ast = Lit(Int(1L))
  for
    op in [
      @plan.Op::Not,
      Equal,
      Less,
      AtMost,
      Contains,
      Add,
      Sub,
      Times,
      Over(Down),
      Later,
      Since,
      IsNone,
      Known(false),
      UnlessErased(false),
      There,
      Opened,
      OrElse,
      OrErased,
      OrKeep,
      If,
      Digest("k"),
      OrHidden,
    ] {
    assert_true(wrong(Apply(op, [])))
    assert_true(wrong(Apply(op, [one, one, one, one])))
  }
}
