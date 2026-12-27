// That two conditions shut each other out tells that two rules do not meet only where they go by what is so whatever
// numbers there are: a column that never changes. A column that may be changed tells nothing, though nobody changes it in
// this dispatch, and neither does the payload.

///|
/// Two rules about the cup in the payload. The one does something where its condition holds, the other where its own
/// does not (`else_`) or does.
fn on_conditions(
  one : (Wash, @m.Host[Cup, Wash], @m.Event[Cup, Wash]) -> @m.Expr[
    Cup,
    Wash,
    Bool,
  ],
  other : (Wash, @m.Host[Cup, Wash], @m.Event[Cup, Wash]) -> @m.Expr[
    Cup,
    Wash,
    Bool,
  ],
  else_~ : Bool,
) -> String raise {
  let f = cup.f
  let skip = @m.skip(why="it is another")
  told_of_two(
    (i, _, _) => {
      (
        @m.at(cup, e => @m.by_id(e[i.one]), (x, e) => {
          @m.when(one(i, x, e), cup_pen.apply(x.set(f.m, @m.lit(1L)))).otherwise(
            skip,
          )
        }),
        @m.at(cup, e => @m.by_id(e[i.one]), (x, e) => {
          let does = cup_pen.apply(x.set(f.m, @m.lit(2L)))
          if else_ {
            @m.when(other(i, x, e), skip).otherwise(does)
          } else {
            @m.when(other(i, x, e), does).otherwise(skip)
          }
        }),
      )
    },
    None,
  )
}

///|
test "only what never changes tells that of two conditions one does not hold" {
  let f = cup.f
  let one = @m.lit(1L)
  let two = @m.lit(2L)
  // The one where it holds, the other where it does not.
  inspect(
    on_conditions(
      (_, x, _) => x[f.k].less(one),
      (_, x, _) => x[f.k].less(one),
      else_=true,
    ),
    content="say which is first: Cup.m",
  )
  inspect(
    on_conditions(
      (_, x, _) => x[f.n].less(one),
      (_, x, _) => x[f.n].less(one),
      else_=true,
    ),
    content="say which is first: Cup.m",
  )
  inspect(
    on_conditions(
      (i, _, e) => e[i.here].equals(e[i.there]),
      (i, _, e) => e[i.here].equals(e[i.there]),
      else_=true,
    ),
    content="say which is first: Cup.m",
  )
  // Each where it is another number.
  inspect(
    on_conditions(
      (_, x, _) => x[f.k].equals(one),
      (_, x, _) => x[f.k].equals(two),
      else_=false,
    ),
    content="say which is first: Cup.m",
  )
  inspect(
    on_conditions(
      (_, x, _) => x[f.n].equals(one),
      (_, x, _) => x[f.n].equals(two),
      else_=false,
    ),
    content="say which is first: Cup.m",
  )
}

///|
struct Swap {
  one : @m.Field[Swap, @m.Id[Cup], @m.Told]
  other : @m.Field[Swap, @m.Id[Cup], @m.Told]
}

///|
/// Each of two cups in the payload is given its own number. `apart`: the payload may not name one cup twice.
fn both_are_given(apart~ : Bool) -> String raise {
  let f = cup.f
  let swap : @m.Interaction[Swap, Unit, @m.System] = @m.interaction(
    "Swap",
    who=@m.system,
    outcome=@m.done(),
    i => {
      one: i.arg_id("one", cup.name, @m.anyones()),
      other: i.arg_id(
        "other",
        cup.name,
        @m.anyones().on_its_own(why="for this example"),
      ),
    },
    checks=i => {
      if apart {
        [
          @m.check(
            x => {
              @m.choose(
                x[i.one].equals(x[i.other]),
                @m.lit(false),
                @m.lit(true),
              )
            },
            or_refuse=bad,
          ),
        ]
      } else {
        []
      }
    },
  )
  let m = @m.module_("cups", [rack.part(), cup.part(), swap.part()], wires=w => {
    w.when_asked(swap, (i, _) => {
      let gives = (which : @m.Field[Swap, @m.Id[Cup], @m.Told], n : Int64) => {
        @m.at(cup, e => @m.by_id(e[which], missing=@m.refuse(bad)), (x, _) => {
          @m.always(cup_pen.apply(x.set(f.n, @m.lit(n))))
        })
      }
      [gives(i.one, 1L), gives(i.other, 2L)]
    })
  })
  let program = @check.program([m.plan(@kernel.Cap::mint())])
  guard Rules::of(program).iter().find_first(r => r.root().contains("Swap"))
    is Some(rules) &&
    rules.layers() is [[i, j, ..], ..] else {
    fail("no rules of Swap")
  }
  tells(rules.pair(i, j))
}

///|
test "two of a payload are two rows only if the payload may not name one twice" {
  inspect(both_are_given(apart=false), content="say which is first: Cup.n")
  inspect(both_are_given(apart=true), content="say which is first: Cup.n")
}
